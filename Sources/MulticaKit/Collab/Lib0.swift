import Foundation

/// The lib0 binary encoding Yjs, y-protocols and Hocuspocus speak
/// (github.com/dmonad/lib0, `encoding.js` / `decoding.js`).
public enum Lib0Error: Error, Equatable, Sendable {
    case unexpectedEnd
    case overflow
    case invalidUTF8
    case unknownAnyType(UInt8)
}

public struct Lib0Decoder {
    public let bytes: [UInt8]
    public private(set) var position = 0

    public init(_ bytes: [UInt8]) { self.bytes = bytes }
    public init(_ data: Data) { self.bytes = [UInt8](data) }

    public var hasContent: Bool { position < bytes.count }

    public mutating func readUInt8() throws -> UInt8 {
        guard position < bytes.count else { throw Lib0Error.unexpectedEnd }
        defer { position += 1 }
        return bytes[position]
    }

    public mutating func readBytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, position + count <= bytes.count else { throw Lib0Error.unexpectedEnd }
        defer { position += count }
        return Array(bytes[position..<position + count])
    }

    /// Unsigned LEB128, at most 53 bits like a JavaScript number.
    public mutating func readVarUInt() throws -> UInt64 {
        var value: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            let byte = try readUInt8()
            guard shift < 64 else { throw Lib0Error.overflow }
            value |= UInt64(byte & 0x7F) << shift
            shift += 7
            if byte < 0x80 { return value }
            if shift > 63 { throw Lib0Error.overflow }
        }
    }

    public mutating func readVarUIntAsInt() throws -> Int {
        let value = try readVarUInt()
        guard value <= UInt64(Int.max) else { throw Lib0Error.overflow }
        return Int(value)
    }

    /// lib0's signed varint: sign in bit 6 of the first byte, then 6 + 7n bits.
    public mutating func readVarInt() throws -> Int64 {
        var byte = try readUInt8()
        var magnitude = UInt64(byte & 0x3F)
        var shift: UInt64 = 6
        let negative = byte & 0x40 != 0
        while byte & 0x80 != 0 {
            byte = try readUInt8()
            guard shift < 63 else { throw Lib0Error.overflow }
            magnitude |= UInt64(byte & 0x7F) << shift
            shift += 7
        }
        guard magnitude <= UInt64(Int64.max) else { throw Lib0Error.overflow }
        return negative ? -Int64(magnitude) : Int64(magnitude)
    }

    public mutating func readVarUInt8Array() throws -> [UInt8] {
        try readBytes(readVarUIntAsInt())
    }

    public mutating func readVarString() throws -> String {
        let raw = try readVarUInt8Array()
        guard let string = String(bytes: raw, encoding: .utf8) else { throw Lib0Error.invalidUTF8 }
        return string
    }

    private mutating func readBigEndian(_ count: Int) throws -> UInt64 {
        var value: UInt64 = 0
        for byte in try readBytes(count) { value = value << 8 | UInt64(byte) }
        return value
    }

    /// `readAny`: the self-describing values Yjs stores in maps and arrays.
    /// `undefined` reads as `null`; binary and bigint values as their closest JSON.
    public mutating func readAny() throws -> JSONValue {
        let tag = try readUInt8()
        switch tag {
        case 127, 126: return .null
        case 125: return .number(Double(try readVarInt()))
        case 124: return .number(Double(Float(bitPattern: UInt32(try readBigEndian(4)))))
        case 123: return .number(Double(bitPattern: try readBigEndian(8)))
        case 122: return .number(Double(Int64(bitPattern: try readBigEndian(8))))
        case 121: return .bool(false)
        case 120: return .bool(true)
        case 119: return .string(try readVarString())
        case 118:
            var object: [String: JSONValue] = [:]
            for _ in 0..<(try readVarUIntAsInt()) {
                let key = try readVarString()
                object[key] = try readAny()
            }
            return .object(object)
        case 117:
            var array: [JSONValue] = []
            for _ in 0..<(try readVarUIntAsInt()) { array.append(try readAny()) }
            return .array(array)
        case 116:
            return .array(try readVarUInt8Array().map { .number(Double($0)) })
        default:
            throw Lib0Error.unknownAnyType(tag)
        }
    }
}

public struct Lib0Encoder {
    public private(set) var bytes: [UInt8] = []

    public init() {}

    public var data: Data { Data(bytes) }

    public mutating func writeUInt8(_ value: UInt8) { bytes.append(value) }

    public mutating func writeBytes(_ value: [UInt8]) { bytes.append(contentsOf: value) }

    public mutating func writeVarUInt(_ value: UInt64) {
        var rest = value
        while rest > 0x7F {
            bytes.append(UInt8(rest & 0x7F) | 0x80)
            rest >>= 7
        }
        bytes.append(UInt8(rest))
    }

    public mutating func writeVarUInt(_ value: Int) { writeVarUInt(UInt64(max(0, value))) }

    public mutating func writeVarInt(_ value: Int64) {
        let negative = value < 0
        var rest = value.magnitude
        bytes.append((rest > 0x3F ? 0x80 : 0) | (negative ? 0x40 : 0) | UInt8(rest & 0x3F))
        rest >>= 6
        while rest > 0 {
            bytes.append((rest > 0x7F ? 0x80 : 0) | UInt8(rest & 0x7F))
            rest >>= 7
        }
    }

    public mutating func writeVarUInt8Array(_ value: [UInt8]) {
        writeVarUInt(value.count)
        bytes.append(contentsOf: value)
    }

    public mutating func writeVarString(_ value: String) { writeVarUInt8Array(Array(value.utf8)) }

    private mutating func writeBigEndian(_ value: UInt64, count: Int) {
        for index in stride(from: count - 1, through: 0, by: -1) { bytes.append(UInt8(truncatingIfNeeded: value >> (UInt64(index) * 8))) }
    }

    /// `writeAny`, choosing number encodings the way lib0 does.
    public mutating func writeAny(_ value: JSONValue) {
        switch value {
        case .null: writeUInt8(126)
        case .bool(let flag): writeUInt8(flag ? 120 : 121)
        case .string(let string):
            writeUInt8(119)
            writeVarString(string)
        case .number(let number):
            if number.rounded() == number, abs(number) <= 0x7FFF_FFFF {
                writeUInt8(125)
                writeVarInt(Int64(number))
            } else if Double(Float(number)) == number {
                writeUInt8(124)
                writeBigEndian(UInt64(Float(number).bitPattern), count: 4)
            } else {
                writeUInt8(123)
                writeBigEndian(number.bitPattern, count: 8)
            }
        case .array(let array):
            writeUInt8(117)
            writeVarUInt(array.count)
            for element in array { writeAny(element) }
        case .object(let object):
            writeUInt8(118)
            writeVarUInt(object.count)
            for (key, element) in object.sorted(by: { $0.key < $1.key }) {
                writeVarString(key)
                writeAny(element)
            }
        }
    }
}
