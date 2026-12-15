import Foundation

/// Finds the `luvus` binary and starts the background server on request.
public enum ServerLauncher {
    public enum LaunchError: Error, Equatable, CustomStringConvertible {
        case binaryNotFound
        case failed(status: Int32, output: String)
        case socketNeverAppeared(String)

        public var description: String {
            switch self {
            case .binaryNotFound:
                return "Cannot find the `luvus` binary. Set its path in Settings."
            case let .failed(status, output):
                let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
                return "`luvus server start` exited with status \(status)"
                    + (detail.isEmpty ? "." : ":\n\(detail)")
            case .socketNeverAppeared(let path):
                return "The server did not open \(path) in time."
            }
        }
    }

    /// Candidate locations, in order. Apps launched from Finder get a minimal
    /// PATH, so common install locations are listed explicitly.
    public static func candidates(
        configured: String?,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        userHome: String = NSHomeDirectory()
    ) -> [String] {
        var paths: [String] = []
        if let configured = configured?.trimmingCharacters(in: .whitespacesAndNewlines), !configured.isEmpty {
            paths.append((configured as NSString).expandingTildeInPath)
        }
        for directory in (environment["PATH"] ?? "").split(separator: ":") where !directory.isEmpty {
            paths.append((String(directory) as NSString).appendingPathComponent("luvus"))
        }
        paths.append(contentsOf: [
            "/opt/homebrew/bin/luvus",
            "/usr/local/bin/luvus",
            (userHome as NSString).appendingPathComponent(".cargo/bin/luvus"),
            (userHome as NSString).appendingPathComponent(".local/bin/luvus"),
        ])
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    public static func locateBinary(
        configured: String?,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String? {
        // An explicitly configured path wins or fails; never silently fall back.
        if let configured = configured?.trimmingCharacters(in: .whitespacesAndNewlines), !configured.isEmpty {
            let path = (configured as NSString).expandingTildeInPath
            return isExecutable(path) ? path : nil
        }
        return candidates(configured: nil, environment: environment).first(where: isExecutable)
    }

    /// Environment for the child: inherited, minus selectors that could route
    /// the command to another server, plus `LUVUS_HOME` when the app uses a
    /// non-default home.
    public static func childEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        home: String?
    ) -> [String: String] {
        var environment = base
        environment.removeValue(forKey: "LUVUS_SOCKET_PATH")
        environment.removeValue(forKey: "LUVUS_SESSION")
        if let home { environment["LUVUS_HOME"] = home }
        return environment
    }

    public static func arguments(session: String?) -> [String] {
        var arguments: [String] = []
        if let session { arguments += ["--session", session] }
        arguments += ["server", "start"]
        return arguments
    }

    /// Run `luvus [--session <name>] server start` and wait for the client
    /// socket to accept connections. Blocking; call off the main thread.
    public static func start(
        binary: String,
        home: String?,
        session: String?,
        socketPath: String,
        timeout: TimeInterval = 10
    ) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments(session: session)
        process.environment = childEnvironment(home: home)
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LaunchError.failed(
                status: process.terminationStatus,
                output: String(decoding: data, as: UTF8.self)
            )
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let connection = try? Connection.open(socketPath: socketPath) {
                connection.close()
                return
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw LaunchError.socketNeverAppeared(socketPath)
    }
}
