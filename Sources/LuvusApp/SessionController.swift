import AppKit
import LuvusCore
import Observation

/// Owns the attachment to one Luvus session and the terminal surface.
@MainActor
@Observable
final class SessionController: TerminalViewDelegate {
    enum Phase: Equatable {
        case connecting
        case noServer
        case starting
        case attached
        case detached(String)
        case failed(String)
    }

    private(set) var phase: Phase = .connecting
    private(set) var sessionName: String? // nil = default session
    private(set) var lastError: String?

    @ObservationIgnored let terminalView = TerminalView(frame: NSRect(x: 0, y: 0, width: 960, height: 600))
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var connection: Connection?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var sentSize: (UInt16, UInt16)?
    @ObservationIgnored let effects = Effects()

    init(settings: AppSettings) {
        self.settings = settings
        terminalView.delegate = self
        terminalView.setFont(settings.resolvedFont)
    }

    var title: String {
        guard let sessionName else { return "Luvus Mac Client" }
        return "Luvus Mac Client · \(sessionName)"
    }

    var locator: SessionLocator {
        SessionLocator(home: SessionLocator.resolveHome(override: settings.homeOverride))
    }

    var socketPath: String { locator.clientSocketPath(session: sessionName) }

    var displayHome: String {
        (locator.home as NSString).abbreviatingWithTildeInPath
    }

    var resolvedBinary: String? { ServerLauncher.locateBinary(configured: settings.binaryPath) }

    // MARK: - Lifecycle

    func connect() {
        disconnect(sendDetach: false)
        generation += 1
        let attempt = generation
        phase = .connecting
        lastError = nil
        let path = socketPath
        let size = terminalView.gridFit
        let (cellWidthPx, cellHeightPx) = terminalView.cellPixels
        let request = HandshakeRequest(
            cols: size.cols, rows: size.rows, cellWidthPx: cellWidthPx, cellHeightPx: cellHeightPx,
            colors: terminalView.palette.terminalColors
        )
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<Connection, Error>
            do {
                result = .success(try Connection.attach(socketPath: path, request: request))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.finishConnect(result, attempt: attempt, size: (request.cols, request.rows))
                }
            }
        }
    }

    private func finishConnect(_ result: Result<Connection, Error>, attempt: Int, size: (UInt16, UInt16)) {
        guard attempt == generation else {
            if case .success(let stale) = result { stale.close() }
            return
        }
        switch result {
        case .failure(let error as ConnectionError) where error.isServerAbsent:
            phase = .noServer
        case .failure(let error):
            phase = .failed(String(describing: error))
        case .success(let connection):
            self.connection = connection
            sentSize = size
            terminalView.reset()
            phase = .attached
            connection.startReading(
                onMessage: { [weak self] message in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.handle(message, attempt: attempt) }
                    }
                },
                onClose: { [weak self] error in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.connectionClosed(error, attempt: attempt) }
                    }
                }
            )
            terminalView.window?.makeFirstResponder(terminalView)
            // The view may have settled on another size during the handshake.
            let current = terminalView.gridFit
            if current.cols != size.0 || current.rows != size.1 { sendResize(current.cols, current.rows) }
        }
    }

    func startServer() {
        guard let binary = resolvedBinary else {
            lastError = ServerLauncher.LaunchError.binaryNotFound.description
            return
        }
        phase = .starting
        lastError = nil
        let path = socketPath
        let session = sessionName
        let homeOverride = settings.homeOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil : locator.home
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome: String?
            do {
                try ServerLauncher.start(binary: binary, home: homeOverride, session: session, socketPath: path)
                outcome = nil
            } catch {
                outcome = String(describing: error)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let outcome {
                        self.phase = .noServer
                        self.lastError = outcome
                    } else {
                        self.connect()
                    }
                }
            }
        }
    }

    /// Detach cleanly (quit / window close). Panes keep running.
    func disconnect(sendDetach: Bool = true) {
        guard let connection else { return }
        self.connection = nil
        generation += 1
        if sendDetach { connection.sendAndWait(.detach) }
        connection.close()
    }

    /// Detach from the menu: panes keep running and the window offers Reconnect.
    func detach() {
        guard connection != nil else { return }
        disconnect()
        phase = .detached("Detached from the Luvus session. Panes keep running.")
    }

    private func connectionClosed(_ error: Error?, attempt: Int) {
        guard attempt == generation else { return }
        connection?.close()
        connection = nil
        if case .attached = phase {
            phase = .detached(error.map { String(describing: $0) } ?? "The connection to the Luvus server closed.")
        }
    }

    // MARK: - Server messages

    private func handle(_ message: ServerMessage, attempt: Int) {
        guard attempt == generation else { return }
        switch message {
        case .frame(let frame), .preparedFrame(_, let frame):
            terminalView.apply(frame)
        case .frameDiff(let diff):
            terminalView.apply(diff)
        case .notify(let text):
            effects.notify(text)
        case .sound(let cue):
            effects.playSound(cue: cue)
        case .clipboard(let text):
            effects.copy(text)
        case .clipboardTracked(let text, let receipt):
            if effects.copy(text) { connection?.send(.clipboardSucceeded(receipt: receipt)) }
        case .openURL(let url):
            effects.open(url)
        case .switchSession(let name):
            switchSession(to: name)
        case .detach:
            disconnect(sendDetach: false)
            phase = .detached("Detached from the Luvus session. Panes keep running.")
        case .serverShutdown(let reason):
            disconnect(sendDetach: false)
            phase = .detached("The Luvus server stopped (\(reason)).")
        case .endpointIdentity(_, let session):
            let normalized = try? SessionLocator.normalize(sessionName: session)
            if let normalized { sessionName = normalized } else if session == SessionLocator.defaultSessionName { sessionName = nil }
        case .welcome, .ready, .healthCheck, .ignored:
            break
        }
    }

    private func switchSession(to name: String) {
        guard let normalized = try? SessionLocator.normalize(sessionName: name) else {
            lastError = "Ignored a switch to an invalid session name."
            return
        }
        // The server's selector has already prepared the target session.
        connection?.sendAndWait(.detach)
        disconnect(sendDetach: false)
        sessionName = normalized
        connect()
    }

    // MARK: - TerminalViewDelegate

    func terminalView(_ view: TerminalView, send message: ClientMessage) {
        connection?.send(message)
    }

    func terminalView(_ view: TerminalView, didResizeTo cols: UInt16, rows: UInt16) {
        sendResize(cols, rows)
    }

    func terminalViewDidRegainFocus(_ view: TerminalView) {
        // Like the TUI client: resend the size, which forces a full repaint.
        guard connection != nil else { return }
        let size = view.gridFit
        sendResize(size.cols, size.rows, force: true)
    }

    private func sendResize(_ cols: UInt16, _ rows: UInt16, force: Bool = false) {
        guard let connection else { return }
        if !force, let sentSize, sentSize == (cols, rows) { return }
        sentSize = (cols, rows)
        let (cellWidthPx, cellHeightPx) = terminalView.cellPixels
        connection.send(.resize(cols: cols, rows: rows, cellWidthPx: cellWidthPx, cellHeightPx: cellHeightPx))
    }

    func applyFont() {
        terminalView.setFont(settings.resolvedFont)
        guard let connection else { return }
        let (cellWidthPx, cellHeightPx) = terminalView.cellPixels
        connection.send(.cellPixels(cellWidthPx: cellWidthPx, cellHeightPx: cellHeightPx))
        let size = terminalView.gridFit
        sendResize(size.cols, size.rows, force: true)
    }
}
