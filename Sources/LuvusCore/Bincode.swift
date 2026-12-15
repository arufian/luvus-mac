import Foundation

/// Errors raised while decoding a bincode payload.
public enum BincodeError: Error, Equatable, CustomStringConvertible {
    case unexpectedEnd
    case invalidVarintMarker(UInt8)
    case integerOverflow
    case invalidBool(UInt8)
    case invalidOptionTag(UInt8)
    case invalidUTF8
    case invalidChar
    case lengthLimit(UInt64)

    public var description: String {
        switch self {
        case .unexpectedEnd: return "unexpected end of message"
        case .invalidVarintMarker(let byte): return "invalid varint marker \(byte)"
        case .integerOverflow: return "integer does not fit the target type"
        case .invalidBool(let byte): return "invalid bool byte \(byte)"
        case .invalidOptionTag(let byte): return "invalid option tag \(byte)"
        case .invalidUTF8: return "string is not valid UTF-8"
        case .invalidChar: return "invalid char encoding"
        case .lengthLimit(let length): return "length \(length) exceeds the remaining input"
        }
    }
}

/// Writer for the bincode 2 `standard()` configuration used by Luvus:
/// little-endian, variable-length unsigned integers, `u8` written raw,
/// enum variants as varint `u32`, sequences and strings prefixed with a
/// varint `u64` length, and `char` as raw UTF-8 bytes.
public struct BincodeWriter {
    public private(set) var bytes: [UInt8] = []

    public init() {}

    public mutating func u8(_ value: UInt8) { bytes.append(value) }

    public mutating func bool(_ value: Bool) { bytes.append(value ? 1 : 0) }

    public mutating func varint(_ value: UInt64) {
        switch value {
        case 0..<251:
            bytes.append(UInt8(value))
        case 251...UInt64(UInt16.max):
            bytes.append(251)
            appendLittleEndian(UInt16(value))
        case (UInt64(UInt16.max) + 1)...UInt64(UInt32.max):
            bytes.append(252)
            appendLittleEndian(UInt32(value))
        default:
            bytes.append(253)
            appendLittleEndian(value)
        }
    }

    public mutating func u16(_ value: UInt16) { varint(UInt64(value)) }
    public mutating func u32(_ value: UInt32) { varint(UInt64(value)) }
    public mutating func u64(_ value: UInt64) { varint(value) }

    public mutating func variant(_ index: UInt32) { u32(index) }

    public mutating func string(_ value: String) {
        let utf8 = Array(value.utf8)
        varint(UInt64(utf8.count))
        bytes.append(contentsOf: utf8)
    }

    public mutating func char(_ value: Character) {
        // A Rust `char` is one Unicode scalar; callers pass single-scalar characters.
        let scalar = value.unicodeScalars.first ?? "\u{0}"
        bytes.append(contentsOf: Array(String(scalar).utf8))
    }

    public mutating func byteSequence(_ value: [UInt8]) {
        varint(UInt64(value.count))
        bytes.append(contentsOf: value)
    }

    public mutating func option<T>(_ value: T?, _ body: (inout BincodeWriter, T) -> Void) {
        if let value {
            bytes.append(1)
            body(&self, value)
        } else {
            bytes.append(0)
        }
    }

    private mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }
}

/// Reader for the same bincode configuration as `BincodeWriter`.
public struct BincodeReader {
    private let bytes: [UInt8]
    public private(set) var offset: Int = 0

    public init(_ bytes: [UInt8]) { self.bytes = bytes }

    public var remaining: Int { bytes.count - offset }
    public var isAtEnd: Bool { offset >= bytes.count }

    public mutating func u8() throws -> UInt8 {
        guard offset < bytes.count else { throw BincodeError.unexpectedEnd }
        defer { offset += 1 }
        return bytes[offset]
    }

    public mutating func bool() throws -> Bool {
        let byte = try u8()
        switch byte {
        case 0: return false
        case 1: return true
        default: throw BincodeError.invalidBool(byte)
        }
    }

    public mutating func varint() throws -> UInt64 {
        let marker = try u8()
        switch marker {
        case 0..<251: return UInt64(marker)
        case 251: return UInt64(try littleEndian(UInt16.self))
        case 252: return UInt64(try littleEndian(UInt32.self))
        case 253: return try littleEndian(UInt64.self)
        default: throw BincodeError.invalidVarintMarker(marker)
        }
    }

    public mutating func u16() throws -> UInt16 {
        let value = try varint()
        guard value <= UInt64(UInt16.max) else { throw BincodeError.integerOverflow }
        return UInt16(value)
    }

    public mutating func u32() throws -> UInt32 {
        let value = try varint()
        guard value <= UInt64(UInt32.max) else { throw BincodeError.integerOverflow }
        return UInt32(value)
    }

    public mutating func u64() throws -> UInt64 { try varint() }

    public mutating func variant() throws -> UInt32 { try u32() }

    /// Length of a sequence or string, bounded by the remaining input so a
    /// corrupt prefix cannot trigger a huge allocation.
    public mutating func length(minimumElementSize: Int = 1) throws -> Int {
        let length = try varint()
        let bound = UInt64(remaining / max(minimumElementSize, 1))
        guard length <= bound else { throw BincodeError.lengthLimit(length) }
        return Int(length)
    }

    public mutating func string() throws -> String {
        let count = try length()
        let slice = bytes[offset..<(offset + count)]
        offset += count
        guard let value = String(bytes: slice, encoding: .utf8) else {
            throw BincodeError.invalidUTF8
        }
        return value
    }

    public mutating func char() throws -> Character {
        let first = try u8()
        let width: Int
        switch first {
        case 0x00...0x7F: width = 1
        case 0xC0...0xDF: width = 2
        case 0xE0...0xEF: width = 3
        case 0xF0...0xF7: width = 4
        default: throw BincodeError.invalidChar
        }
        var utf8 = [first]
        for _ in 1..<width { utf8.append(try u8()) }
        guard let string = String(bytes: utf8, encoding: .utf8),
              string.unicodeScalars.count == 1,
              let character = string.first
        else { throw BincodeError.invalidChar }
        return character
    }

    public mutating func byteSequence() throws -> [UInt8] {
        let count = try length()
        defer { offset += count }
        return Array(bytes[offset..<(offset + count)])
    }

    public mutating func option<T>(_ body: (inout BincodeReader) throws -> T) throws -> T? {
        let tag = try u8()
        switch tag {
        case 0: return nil
        case 1: return try body(&self)
        default: throw BincodeError.invalidOptionTag(tag)
        }
    }

    public mutating func sequence<T>(minimumElementSize: Int = 1, _ body: (inout BincodeReader) throws -> T) throws -> [T] {
        let count = try length(minimumElementSize: minimumElementSize)
        var values: [T] = []
        values.reserveCapacity(count)
        for _ in 0..<count { values.append(try body(&self)) }
        return values
    }

    private mutating func littleEndian<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
        let size = MemoryLayout<T>.size
        guard remaining >= size else { throw BincodeError.unexpectedEnd }
        var value: T = 0
        for index in 0..<size {
            value |= T(bytes[offset + index]) << (8 * index)
        }
        offset += size
        return value
    }
}
