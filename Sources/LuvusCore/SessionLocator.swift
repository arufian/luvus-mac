import Foundation

/// Resolves Luvus home, session directories and socket paths with the same
/// rules as `src/persist.rs` and `src/session.rs`.
public struct SessionLocator: Sendable, Equatable {
    public static let defaultSessionName = "default"
    public static let maxSessionNameLength = 64

    public var home: String
    public var userID: UInt32

    public init(home: String, userID: UInt32 = getuid()) {
        self.home = home
        self.userID = userID
    }

    /// Home selection: explicit override, then `$LUVUS_HOME`, then `~/.luvus`
    /// (the release-build default).
    public static func resolveHome(
        override: String?,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        userHome: String = NSHomeDirectory()
    ) -> String {
        if let override = override?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            return (override as NSString).expandingTildeInPath
        }
        if let env = environment["LUVUS_HOME"], !env.isEmpty {
            return env
        }
        return (userHome as NSString).appendingPathComponent(".luvus")
    }

    /// `nil` means the default session. Throws for names Luvus would reject.
    public static func normalize(sessionName: String) throws -> String? {
        if sessionName == defaultSessionName { return nil }
        guard !sessionName.isEmpty, sessionName.utf8.count <= maxSessionNameLength,
              sessionName.utf8.allSatisfy({ byte in
                  (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A)
                      || (byte >= 0x61 && byte <= 0x7A) || byte == 0x2E || byte == 0x5F || byte == 0x2D
              }),
              sessionName != ".", sessionName != ".."
        else {
            throw LocatorError.invalidSessionName(sessionName)
        }
        return sessionName
    }

    public enum LocatorError: Error, Equatable, CustomStringConvertible {
        case invalidSessionName(String)

        public var description: String {
            switch self {
            case .invalidSessionName(let name): return "invalid session name \"\(name)\""
            }
        }
    }

    public func sessionDirectory(_ name: String?) -> String {
        guard let name else { return home }
        return ((home as NSString).appendingPathComponent("sessions") as NSString).appendingPathComponent(name)
    }

    public func clientSocketPath(session name: String?) -> String {
        socketPath(session: name, fileName: "luvus-client.sock", role: "client")
    }

    public func apiSocketPath(session name: String?) -> String {
        socketPath(session: name, fileName: "luvus.sock", role: "api")
    }

    /// Paths of 100 bytes or more use an owner-scoped alias, because macOS
    /// limits `sun_path` to 103 bytes.
    func socketPath(session name: String?, fileName: String, role: String) -> String {
        let logical = (sessionDirectory(name) as NSString).appendingPathComponent(fileName)
        let bytes = Array(logical.utf8)
        guard bytes.count >= 100 else { return logical }
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        let hex = String(hash, radix: 16)
        let padded = String(repeating: "0", count: max(0, 16 - hex.count)) + hex
        return "/private/tmp/luvus-\(userID)/\(padded)-\(role).sock"
    }
}
