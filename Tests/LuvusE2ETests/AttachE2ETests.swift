import Foundation
import Testing
@testable import LuvusCore

/// End-to-end tests against a real Luvus server in an isolated temporary home.
/// Enabled only when `LUVUS_E2E_BINARY` points at the binary under test, e.g.
/// `LUVUS_E2E_BINARY=/path/to/luvus swift test --filter LuvusE2ETests`.
/// The user's own `~/.luvus` server is never touched.
final class IsolatedServer: @unchecked Sendable {
    let binary: String
    let home: String
    let locator: SessionLocator

    init(binary: String) throws {
        self.binary = binary
        // A short path keeps the client socket under the 100-byte alias limit
        // most of the time; the alias rule is exercised either way.
        let directory = "/private/tmp/luvus-mac-e2e-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        home = directory
        locator = SessionLocator(home: directory)
    }

    var socketPath: String { locator.clientSocketPath(session: nil) }

    func start() throws {
        try ServerLauncher.start(binary: binary, home: home, session: nil, socketPath: socketPath, timeout: 20)
    }

    func run(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.environment = ServerLauncher.childEnvironment(home: home)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }

    func stop() {
        _ = run(["server", "stop"])
        try? FileManager.default.removeItem(atPath: home)
    }
}

/// Collects decoded frames from a live attachment into a grid.
final class LiveClient: @unchecked Sendable {
    let connection: Connection
    private let lock = NSLock()
    private var grid = TerminalGrid()
    private var messages: [ServerMessage] = []
    private var closedError: Error?
    private(set) var closed = false

    init(socketPath: String, cols: UInt16 = 100, rows: UInt16 = 30) throws {
        connection = try Connection.attach(socketPath: socketPath, request: HandshakeRequest(
            cols: cols, rows: rows, cellWidthPx: 8, cellHeightPx: 17,
            colors: Palette.dark.terminalColors
        ))
        connection.startReading(
            onMessage: { [weak self] message in
                guard let self else { return }
                self.lock.withLock {
                    self.messages.append(message)
                    switch message {
                    case .frame(let frame): self.grid.apply(frame)
                    case .frameDiff(let diff): self.grid.apply(diff)
                    default: break
                    }
                }
            },
            onClose: { [weak self] error in
                guard let self else { return }
                self.lock.withLock {
                    self.closed = true
                    self.closedError = error
                }
            }
        )
    }

    var snapshot: TerminalGrid { lock.withLock { grid } }
    var received: [ServerMessage] { lock.withLock { messages } }
    var isClosed: Bool { lock.withLock { closed } }

    func waitFor(timeout: TimeInterval = 15, _ condition: (LiveClient) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition(self) { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return condition(self)
    }

    func type(_ text: String) {
        for event in KeyTranslator.textEvents(text) {
            connection.send(.key(event))
        }
    }
}

let e2eBinary = ProcessInfo.processInfo.environment["LUVUS_E2E_BINARY"]

@Suite("E2E against an isolated Luvus server", .serialized, .enabled(if: e2eBinary != nil))
struct AttachE2ETests {
    @Test func startAttachTypeResizeDetachReattach() throws {
        let server = try IsolatedServer(binary: try #require(e2eBinary))
        defer { server.stop() }

        // No server yet: the socket is absent, which the app shows as "Start server".
        do {
            _ = try Connection.open(socketPath: server.socketPath)
            Issue.record("expected no server before start")
        } catch let error as ConnectionError {
            #expect(error.isServerAbsent)
        }

        // FR-3: start on request and wait for the socket.
        try server.start()

        // FR-2 / FR-4: handshake (negotiating 22 or 20) and first full frame.
        let client = try LiveClient(socketPath: server.socketPath)
        print("E2E negotiated protocol \(client.connection.protocolVersion)")
        #expect(supportedProtocolVersions.contains(client.connection.protocolVersion))
        #expect(client.waitFor { $0.snapshot.width == 100 && $0.snapshot.height == 30 })
        #expect(client.waitFor { !$0.snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })

        // Let the shell in the first pane come up before typing.
        Thread.sleep(forTimeInterval: 1.5)

        // FR-5: typed key events reach the focused pane and come back as diffs.
        client.type("echo luvus-e2e-$((40+2))\n")
        #expect(client.waitFor { $0.snapshot.text.contains("luvus-e2e-42") },
                "typed command output not visible:\n\(client.snapshot.text)")

        // FR-5: bracketed paste.
        client.connection.send(.paste("echo pasted-$((1+1))"))
        client.connection.send(.key(KeyEvent(.enter)))
        #expect(client.waitFor { $0.snapshot.text.contains("pasted-2") },
                "pasted command output not visible:\n\(client.snapshot.text)")

        // FR-7: mouse events are accepted without dropping the connection.
        client.connection.send(.mouse(MouseEvent(kind: .moved, column: 50, row: 10)))
        client.connection.send(.mouse(MouseEvent(kind: .scrollUp, column: 50, row: 10)))
        client.connection.send(.mouse(MouseEvent(kind: .scrollDown, column: 50, row: 10)))

        // FR-8: resize produces a full frame with the new dimensions.
        client.connection.send(.resize(cols: 120, rows: 40, cellWidthPx: 8, cellHeightPx: 17))
        #expect(client.waitFor { $0.snapshot.width == 120 && $0.snapshot.height == 40 })
        #expect(!client.isClosed)

        // FR-11: detach leaves the server running; a second attach works and
        // still shows the earlier output.
        client.connection.sendAndWait(.detach)
        #expect(client.waitFor { $0.isClosed || $0.received.contains(.detach) })
        client.connection.close()

        let again = try LiveClient(socketPath: server.socketPath, cols: 120, rows: 40)
        #expect(again.waitFor { $0.snapshot.text.contains("luvus-e2e-42") },
                "output lost after reattach:\n\(again.snapshot.text)")
        again.connection.sendAndWait(.detach)
        again.connection.close()
    }

    @Test func mismatchedHelloIsRejectedWithWelcomeError() throws {
        let server = try IsolatedServer(binary: try #require(e2eBinary))
        defer { server.stop() }
        try server.start()

        let connection = try Connection.open(socketPath: server.socketPath)
        defer { connection.close() }
        try connection.writeNow(.hello(version: 1, cols: 80, rows: 24))
        guard case let .welcome(version, error) = try connection.readMessage() else {
            Issue.record("expected Welcome")
            return
        }
        #expect(supportedProtocolVersions.contains(version))
        #expect(error != nil)
    }
}
