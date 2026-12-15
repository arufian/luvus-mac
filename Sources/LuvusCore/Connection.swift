import Darwin
import Foundation

public enum ConnectionError: Error, Equatable, CustomStringConvertible {
    case socketPathTooLong(String)
    case socketFailed(Int32)
    case connectFailed(path: String, errno: Int32)
    case closed
    case timedOut
    case io(Int32)
    case versionMismatch(server: UInt32, client: UInt32)
    case handshakeRejected(String)
    case unexpectedHandshake

    public var description: String {
        switch self {
        case .socketPathTooLong(let path): return "socket path is too long: \(path)"
        case .socketFailed(let code): return "cannot create socket: \(String(cString: strerror(code)))"
        case .connectFailed(let path, let code):
            return "cannot connect to \(path): \(String(cString: strerror(code)))"
        case .closed: return "the Luvus server closed the connection"
        case .timedOut: return "timed out waiting for the Luvus server"
        case .io(let code): return "socket error: \(String(cString: strerror(code)))"
        case .versionMismatch(let server, _):
            let supported = supportedProtocolVersions.map(String.init).joined(separator: ", ")
            return "The Luvus server speaks protocol \(server); this app supports \(supported). "
                + "Run `luvus server restart` after upgrading Luvus (your session is saved), "
                + "or update the app."
        case .handshakeRejected(let reason):
            return "server: \(reason). An older Luvus server is likely still running; "
                + "run `luvus server restart` (your session is saved)."
        case .unexpectedHandshake: return "unexpected handshake message from the server"
        }
    }

    /// True when the server is simply not there, as opposed to a broken one.
    public var isServerAbsent: Bool {
        if case .connectFailed(_, let code) = self {
            return code == ENOENT || code == ECONNREFUSED
        }
        return false
    }
}

/// Handshake parameters sent by the display client.
public struct HandshakeRequest: Sendable {
    public var cols: UInt16
    public var rows: UInt16
    public var cellWidthPx: UInt16
    public var cellHeightPx: UInt16
    public var colors: TerminalColors?

    public init(cols: UInt16, rows: UInt16, cellWidthPx: UInt16, cellHeightPx: UInt16, colors: TerminalColors?) {
        self.cols = cols
        self.rows = rows
        self.cellWidthPx = cellWidthPx
        self.cellHeightPx = cellHeightPx
        self.colors = colors
    }
}

/// One attachment to a Luvus server's binary client socket. Reads happen on a
/// dedicated thread; writes go through a serial queue in submission order.
public final class Connection: @unchecked Sendable {
    public let socketPath: String
    private let fd: Int32
    private let writeQueue = DispatchQueue(label: "luvus.connection.write")
    private let lock = NSLock()
    private var isClosed = false
    /// Protocol agreed in the handshake; selects the frame decoding shape.
    public private(set) var protocolVersion: UInt32 = luvusProtocolVersion

    private init(socketPath: String, fd: Int32) {
        self.socketPath = socketPath
        self.fd = fd
    }

    deinit { close() }

    /// Open a connected Unix stream socket.
    public static func open(socketPath: String) throws -> Connection {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard pathBytes.count < capacity else { throw ConnectionError.socketPathTooLong(socketPath) }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: pathBytes)
            buffer[pathBytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ConnectionError.socketFailed(errno) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(fd)
            throw ConnectionError.connectFailed(path: socketPath, errno: code)
        }
        return Connection(socketPath: socketPath, fd: fd)
    }

    /// Run the version-checked handshake synchronously (call off the main thread).
    /// Returns `probeTerminal` from the server's `Ready`.
    @discardableResult
    public func handshake(
        _ request: HandshakeRequest,
        version: UInt32 = luvusProtocolVersion,
        timeout: TimeInterval = 5
    ) throws -> Bool {
        setReceiveTimeout(timeout)
        defer { setReceiveTimeout(0) }
        protocolVersion = version
        try writeNow(.hello(version: version, cols: request.cols, rows: request.rows))
        switch try readMessage() {
        case let .welcome(serverVersion, error):
            // A mismatch reply carries the server's own version and an error.
            guard serverVersion == version else {
                throw ConnectionError.versionMismatch(server: serverVersion, client: version)
            }
            if let error { throw ConnectionError.handshakeRejected(error) }
        default:
            throw ConnectionError.unexpectedHandshake
        }
        guard case let .ready(probeTerminal) = try readMessage() else {
            throw ConnectionError.unexpectedHandshake
        }
        if probeTerminal {
            try writeNow(.terminalColors(request.colors))
        }
        try writeNow(.cellPixels(cellWidthPx: request.cellWidthPx, cellHeightPx: request.cellHeightPx))
        return probeTerminal
    }

    /// Open and handshake, preferring the newest protocol. When the server
    /// answers with another supported version, reconnect speaking that one
    /// (the server closes the socket after a mismatch reply).
    public static func attach(socketPath: String, request: HandshakeRequest) throws -> Connection {
        var version = supportedProtocolVersions[0]
        var attempted = Set<UInt32>()
        while true {
            attempted.insert(version)
            let connection = try Connection.open(socketPath: socketPath)
            do {
                try connection.handshake(request, version: version)
                return connection
            } catch let ConnectionError.versionMismatch(server, _)
                where supportedProtocolVersions.contains(server) && !attempted.contains(server) {
                connection.close()
                version = server
            } catch {
                connection.close()
                throw error
            }
        }
    }

    /// Start the reader thread. `onMessage` runs on that thread, in order.
    /// `onClose` runs once when the stream ends or fails.
    public func startReading(
        onMessage: @escaping @Sendable (ServerMessage) -> Void,
        onClose: @escaping @Sendable (Error?) -> Void
    ) {
        let thread = Thread { [self] in
            while true {
                do {
                    onMessage(try readMessage())
                } catch {
                    let closedByUs = lock.withLock { isClosed }
                    onClose(closedByUs ? nil : error)
                    return
                }
            }
        }
        thread.name = "luvus.connection.read"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Queue a message. Errors surface through the reader's `onClose`.
    public func send(_ message: ClientMessage) {
        let bytes = Framing.frame(message)
        writeQueue.async { [self] in
            try? writeAll(bytes)
        }
    }

    /// Queue a message and wait until it has been written.
    public func sendAndWait(_ message: ClientMessage) {
        let bytes = Framing.frame(message)
        writeQueue.sync { [self] in
            try? writeAll(bytes)
        }
    }

    public func close() {
        let shouldClose = lock.withLock { () -> Bool in
            guard !isClosed else { return false }
            isClosed = true
            return true
        }
        guard shouldClose else { return }
        shutdown(fd, SHUT_RDWR)
        Darwin.close(fd)
    }

    // MARK: - Blocking I/O

    func writeNow(_ message: ClientMessage) throws {
        try writeQueue.sync { try writeAll(Framing.frame(message)) }
    }

    private func writeAll(_ bytes: [UInt8]) throws {
        var offset = 0
        while offset < bytes.count {
            let written = bytes[offset...].withUnsafeBytes { buffer in
                Darwin.write(fd, buffer.baseAddress, buffer.count)
            }
            if written < 0 {
                if errno == EINTR { continue }
                throw ConnectionError.io(errno)
            }
            offset += written
        }
    }

    func readMessage() throws -> ServerMessage {
        let prefix = try readExact(4)
        let length = try Framing.payloadLength(prefix: prefix)
        let payload = try readExact(length)
        return try ServerMessage.decode(payload, protocolVersion: protocolVersion)
    }

    private func readExact(_ count: Int) throws -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let received = buffer[offset...].withUnsafeMutableBytes { pointer in
                Darwin.read(fd, pointer.baseAddress, pointer.count)
            }
            if received == 0 { throw ConnectionError.closed }
            if received < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { throw ConnectionError.timedOut }
                throw ConnectionError.io(errno)
            }
            offset += received
        }
        return buffer
    }

    private func setReceiveTimeout(_ seconds: TimeInterval) {
        var value = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - floor(seconds)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &value, socklen_t(MemoryLayout<timeval>.size))
    }
}
