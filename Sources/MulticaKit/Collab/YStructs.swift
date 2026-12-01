import Foundation

// The building blocks of a Yjs document, as `yjs/src/structs` defines them.
// Only what a reader needs: this replica integrates updates from others and
// never authors content of its own.

/// A struct's identity: the client that created it and its logical clock.
public struct YID: Hashable, Sendable {
    public var client: UInt64
    public var clock: Int

    public init(client: UInt64, clock: Int) {
        self.client = client
        self.clock = clock
    }
}

enum YContent {
    case deleted(Int)
    case json([JSONValue])
    case binary([UInt8])
    /// UTF-16 code units: Yjs measures text the way JavaScript strings do.
    case string([UInt16])
    case embed(JSONValue)
    case format(key: String, value: JSONValue)
    case type(YType)
    case any([JSONValue])
    case doc(guid: String)

    var length: Int {
        switch self {
        case .deleted(let length): length
        case .json(let values), .any(let values): values.count
        case .string(let units): units.count
        case .binary, .embed, .format, .type, .doc: 1
        }
    }

    /// Counts towards a list's length (formatting marks and tombstones do not).
    var isCountable: Bool {
        switch self {
        case .deleted, .format: false
        default: true
        }
    }

    /// Splits at `offset`, keeping lone surrogates out of either half the way
    /// `ContentString.splice` does.
    func split(at offset: Int) -> (YContent, YContent) {
        switch self {
        case .deleted(let length): return (.deleted(offset), .deleted(length - offset))
        case .json(let values): return (.json(Array(values[..<offset])), .json(Array(values[offset...])))
        case .any(let values): return (.any(Array(values[..<offset])), .any(Array(values[offset...])))
        case .string(let units):
            var left = Array(units[..<offset])
            var right = Array(units[offset...])
            if let last = left.last, UTF16.isLeadSurrogate(last) {
                left[left.count - 1] = 0xFFFD
                if !right.isEmpty { right[0] = 0xFFFD }
            }
            return (.string(left), .string(right))
        default: return (self, self)
        }
    }

    /// The value a map entry holding this content reads as.
    var lastValue: JSONValue? {
        switch self {
        case .json(let values), .any(let values): values.last
        case .string(let units): .string(String(decoding: units, as: UTF16.self))
        case .embed(let value): value
        case .binary(let bytes): .array(bytes.map { .number(Double($0)) })
        default: nil
        }
    }
}

/// Where an item belongs before it is integrated.
enum YParent {
    case none
    case root(String)
    case item(YID)
    case type(YType)
}

/// An `Item`, or a `GC` placeholder for content that was garbage collected.
final class YItem {
    var id: YID
    var length: Int
    var origin: YID?
    var rightOrigin: YID?
    var parent: YParent
    var parentSub: String?
    var content: YContent
    var deleted: Bool
    var isGC: Bool
    weak var left: YItem?
    weak var right: YItem?

    init(id: YID, origin: YID?, rightOrigin: YID?, parent: YParent, parentSub: String?, content: YContent) {
        self.id = id
        self.length = content.length
        self.origin = origin
        self.rightOrigin = rightOrigin
        self.parent = parent
        self.parentSub = parentSub
        self.content = content
        self.deleted = false
        self.isGC = false
    }

    init(gc id: YID, length: Int) {
        self.id = id
        self.length = length
        self.parent = .none
        self.content = .deleted(length)
        self.deleted = true
        self.isGC = true
    }

    var lastID: YID { YID(client: id.client, clock: id.clock + length - 1) }

    var parentType: YType? {
        if case .type(let type) = parent { return type }
        return nil
    }

    var isVisible: Bool { !deleted && content.isCountable }
}

/// A shared type: the root fragment, an XML element or text, a map or array.
final class YType {
    enum Kind: Equatable {
        /// A root type, named by the document; its kind is decided by whoever reads it.
        case root
        case array
        case map
        case text
        case xmlElement(String)
        case xmlFragment
        case xmlHook(String)
        case xmlText
    }

    let kind: Kind
    weak var item: YItem?
    weak var start: YItem?
    /// For each key, the rightmost item set for it.
    var map: [String: YItem] = [:]

    init(kind: Kind) { self.kind = kind }

    /// Visible children in order.
    var children: [YItem] {
        var result: [YItem] = []
        var cursor = start
        while let item = cursor {
            if item.isVisible { result.append(item) }
            cursor = item.right
        }
        return result
    }

    /// Current map values; deleted keys are absent.
    var entries: [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, item) in map where !item.deleted {
            if let value = item.content.lastValue { result[key] = value }
        }
        return result
    }
}

/// Ranges of deleted clocks per client.
public struct YDeleteSet: Equatable, Sendable {
    public struct Range: Equatable, Sendable {
        public var clock: Int
        public var length: Int
    }

    public var clients: [UInt64: [Range]] = [:]

    public init() {}

    public var isEmpty: Bool { clients.values.allSatisfy(\.isEmpty) }

    mutating func add(client: UInt64, clock: Int, length: Int) {
        guard length > 0 else { return }
        clients[client, default: []].append(Range(clock: clock, length: length))
    }
}

/// A decoded update (v1): the structs per client, and what it deletes.
struct YUpdate {
    var structs: [UInt64: [YItem]] = [:]
    var deleteSet = YDeleteSet()

    enum DecodeError: Error {
        case unknownContent(UInt8)
        case unknownType(Int)
    }

    /// `readClientsStructRefs` and `readDeleteSet` for the v1 encoding.
    init(bytes: [UInt8]) throws {
        var decoder = Lib0Decoder(bytes)
        let clientCount = try decoder.readVarUIntAsInt()
        for _ in 0..<clientCount {
            let structCount = try decoder.readVarUIntAsInt()
            let client = try decoder.readVarUInt()
            var clock = try decoder.readVarUIntAsInt()
            var list: [YItem] = []
            list.reserveCapacity(structCount)
            for _ in 0..<structCount {
                let info = try decoder.readUInt8()
                switch info & 0x1F {
                case 0:
                    let length = try decoder.readVarUIntAsInt()
                    list.append(YItem(gc: YID(client: client, clock: clock), length: length))
                    clock += length
                case 10:
                    // Skip: clocks this update does not carry.
                    clock += try decoder.readVarUIntAsInt()
                default:
                    var origin: YID?
                    var rightOrigin: YID?
                    if info & 0x80 != 0 { origin = try Self.readID(&decoder) }
                    if info & 0x40 != 0 { rightOrigin = try Self.readID(&decoder) }
                    var parent = YParent.none
                    var parentSub: String?
                    // Without an origin the parent is spelled out: a root type by name, or the item holding the type.
                    if info & 0xC0 == 0 {
                        if try decoder.readVarUInt() == 1 {
                            parent = .root(try decoder.readVarString())
                        } else {
                            parent = .item(try Self.readID(&decoder))
                        }
                        if info & 0x20 != 0 { parentSub = try decoder.readVarString() }
                    }
                    let content = try Self.readContent(&decoder, info: info)
                    let item = YItem(
                        id: YID(client: client, clock: clock), origin: origin, rightOrigin: rightOrigin, parent: parent,
                        parentSub: parentSub, content: content)
                    list.append(item)
                    clock += item.length
                }
            }
            structs[client, default: []].append(contentsOf: list)
        }
        let deleteClients = try decoder.readVarUIntAsInt()
        for _ in 0..<deleteClients {
            let client = try decoder.readVarUInt()
            let ranges = try decoder.readVarUIntAsInt()
            for _ in 0..<ranges {
                let clock = try decoder.readVarUIntAsInt()
                let length = try decoder.readVarUIntAsInt()
                deleteSet.add(client: client, clock: clock, length: length)
            }
        }
    }

    static func readID(_ decoder: inout Lib0Decoder) throws -> YID {
        YID(client: try decoder.readVarUInt(), clock: try decoder.readVarUIntAsInt())
    }

    private static func readJSON(_ decoder: inout Lib0Decoder) throws -> JSONValue {
        let text = try decoder.readVarString()
        if text == "undefined" { return .null }
        return (try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) ?? .null
    }

    static func readContent(_ decoder: inout Lib0Decoder, info: UInt8) throws -> YContent {
        switch info & 0x1F {
        case 1: return .deleted(try decoder.readVarUIntAsInt())
        case 2:
            var values: [JSONValue] = []
            for _ in 0..<(try decoder.readVarUIntAsInt()) { values.append(try readJSON(&decoder)) }
            return .json(values)
        case 3: return .binary(try decoder.readVarUInt8Array())
        case 4: return .string(Array(try decoder.readVarString().utf16))
        case 5: return .embed(try readJSON(&decoder))
        case 6:
            let key = try decoder.readVarString()
            return .format(key: key, value: try readJSON(&decoder))
        case 7:
            let ref = try decoder.readVarUIntAsInt()
            switch ref {
            case 0: return .type(YType(kind: .array))
            case 1: return .type(YType(kind: .map))
            case 2: return .type(YType(kind: .text))
            case 3: return .type(YType(kind: .xmlElement(try decoder.readVarString())))
            case 4: return .type(YType(kind: .xmlFragment))
            case 5: return .type(YType(kind: .xmlHook(try decoder.readVarString())))
            case 6: return .type(YType(kind: .xmlText))
            default: throw DecodeError.unknownType(ref)
            }
        case 8:
            var values: [JSONValue] = []
            for _ in 0..<(try decoder.readVarUIntAsInt()) { values.append(try decoder.readAny()) }
            return .any(values)
        case 9:
            let guid = try decoder.readVarString()
            _ = try decoder.readAny()
            return .doc(guid: guid)
        default:
            throw DecodeError.unknownContent(info & 0x1F)
        }
    }
}

/// `encodeStateVector`: the next clock this replica expects from each client.
public func yEncodeStateVector(_ vector: [UInt64: Int]) -> [UInt8] {
    var encoder = Lib0Encoder()
    encoder.writeVarUInt(vector.count)
    for (client, clock) in vector.sorted(by: { $0.key > $1.key }) {
        encoder.writeVarUInt(client)
        encoder.writeVarUInt(clock)
    }
    return encoder.bytes
}

public func yDecodeStateVector(_ bytes: [UInt8]) throws -> [UInt64: Int] {
    var decoder = Lib0Decoder(bytes)
    var vector: [UInt64: Int] = [:]
    for _ in 0..<(try decoder.readVarUIntAsInt()) {
        let client = try decoder.readVarUInt()
        vector[client] = try decoder.readVarUIntAsInt()
    }
    return vector
}

/// An update that carries nothing: no structs, no deletions.
public let yEmptyUpdate: [UInt8] = [0, 0]
