import Foundation

/// Length-prefixed message framing: a little-endian `u32` byte count followed
/// by the bincode payload. Mirrors `write_message` / `read_message` in Rust.
public enum Framing {
    /// Matches `MAX_FRAME` in `src/ipc/protocol.rs`.
    public static let maxFrame = 64 * 1024 * 1024

    public enum FramingError: Error, Equatable {
        case frameTooLarge(Int)
    }

    public static func frame(_ payload: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(payload.count + 4)
        let length = UInt32(payload.count).littleEndian
        withUnsafeBytes(of: length) { out.append(contentsOf: $0) }
        out.append(contentsOf: payload)
        return out
    }

    public static func frame(_ message: ClientMessage) -> [UInt8] {
        frame(message.encoded())
    }

    /// Parse the length prefix. Returns the payload length or throws when it
    /// exceeds the protocol limit.
    public static func payloadLength(prefix: [UInt8]) throws -> Int {
        precondition(prefix.count == 4)
        let length = Int(prefix[0]) | Int(prefix[1]) << 8 | Int(prefix[2]) << 16 | Int(prefix[3]) << 24
        guard length <= maxFrame else { throw FramingError.frameTooLarge(length) }
        return length
    }

    /// Incremental decoder for a byte stream: feed bytes, take whole payloads.
    public struct StreamDecoder {
        private var buffer: [UInt8] = []
        private var start = 0

        public init() {}

        public mutating func append(_ bytes: some Sequence<UInt8>) {
            buffer.append(contentsOf: bytes)
        }

        /// Next complete payload, or nil when more bytes are needed.
        public mutating func next() throws -> [UInt8]? {
            guard buffer.count - start >= 4 else { compact(); return nil }
            let length = try Framing.payloadLength(prefix: Array(buffer[start..<(start + 4)]))
            guard buffer.count - start - 4 >= length else { compact(); return nil }
            let payload = Array(buffer[(start + 4)..<(start + 4 + length)])
            start += 4 + length
            return payload
        }

        private mutating func compact() {
            if start > 0 {
                buffer.removeFirst(start)
                start = 0
            }
        }
    }
}
