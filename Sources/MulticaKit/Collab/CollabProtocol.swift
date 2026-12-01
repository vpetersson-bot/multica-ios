import Foundation

/// The Hocuspocus wire protocol the collaboration service speaks
/// (`@hocuspocus/server` 4.x): every frame names its document, then carries
/// one message — authentication, a y-protocols sync step or update, or an
/// awareness update.
public enum CollabMessage: Equatable, Sendable {
    /// The server wants a fresh token on the open connection.
    case tokenRequest
    case permissionDenied(reason: String)
    /// `scope` is `read-write` or `readonly`.
    case authenticated(scope: String)
    case syncStep1(stateVector: [UInt8])
    case syncStep2(update: [UInt8])
    case update([UInt8])
    case awareness([UInt8])
    case queryAwareness
    case stateless(String)
    /// The server ended this document's session, e.g. `document-reset` or `reauthenticate`.
    case close(reason: String)
    /// Acknowledges an update: `saved` is false when a read-only connection sent changes.
    case syncStatus(saved: Bool)
    case unknown(type: Int)
}

public struct CollabFrame: Equatable, Sendable {
    public var documentName: String
    public var message: CollabMessage

    public init(documentName: String, message: CollabMessage) {
        self.documentName = documentName
        self.message = message
    }

    enum MessageType: UInt64 {
        case sync = 0, awareness = 1, auth = 2, queryAwareness = 3, syncReply = 4, stateless = 5
        case close = 7, syncStatus = 8
    }

    public static func decode(_ bytes: [UInt8]) throws -> CollabFrame {
        var decoder = Lib0Decoder(bytes)
        // A session-aware address is `name\0session`; the name is what matters.
        let address = try decoder.readVarString()
        let name = address.split(separator: "\0", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? address
        let type = try decoder.readVarUInt()
        let message: CollabMessage
        switch MessageType(rawValue: type) {
        case .sync, .syncReply:
            switch try decoder.readVarUInt() {
            case 0: message = .syncStep1(stateVector: try decoder.readVarUInt8Array())
            case 1: message = .syncStep2(update: try decoder.readVarUInt8Array())
            case 2: message = .update(try decoder.readVarUInt8Array())
            case let other: message = .unknown(type: Int(other))
            }
        case .awareness: message = .awareness(try decoder.readVarUInt8Array())
        case .auth:
            switch try decoder.readVarUInt() {
            case 0: message = .tokenRequest
            case 1: message = .permissionDenied(reason: try decoder.readVarString())
            case 2: message = .authenticated(scope: try decoder.readVarString())
            case let other: message = .unknown(type: Int(other))
            }
        case .queryAwareness: message = .queryAwareness
        case .stateless: message = .stateless(try decoder.readVarString())
        case .close: message = .close(reason: try decoder.readVarString())
        case .syncStatus: message = .syncStatus(saved: try decoder.readVarUInt() == 1)
        case nil: message = .unknown(type: Int(type))
        }
        return CollabFrame(documentName: name, message: message)
    }

    private static func frame(_ name: String, _ type: MessageType, _ body: (inout Lib0Encoder) -> Void) -> [UInt8] {
        var encoder = Lib0Encoder()
        encoder.writeVarString(name)
        encoder.writeVarUInt(type.rawValue)
        body(&encoder)
        return encoder.bytes
    }

    /// The first message for a document: the token, then the client's version.
    public static func authentication(_ name: String, token: String, version: String) -> [UInt8] {
        frame(name, .auth) {
            $0.writeVarUInt(0)
            $0.writeVarString(token)
            $0.writeVarString(version)
        }
    }

    public static func syncStep1(_ name: String, stateVector: [UInt8]) -> [UInt8] {
        frame(name, .sync) {
            $0.writeVarUInt(0)
            $0.writeVarUInt8Array(stateVector)
        }
    }

    public static func syncStep2(_ name: String, update: [UInt8]) -> [UInt8] {
        frame(name, .sync) {
            $0.writeVarUInt(1)
            $0.writeVarUInt8Array(update)
        }
    }

    public static func awareness(_ name: String, update: [UInt8]) -> [UInt8] {
        frame(name, .awareness) { $0.writeVarUInt8Array(update) }
    }

    public static func queryAwareness(_ name: String) -> [UInt8] {
        frame(name, .queryAwareness) { _ in }
    }
}

/// Presence (y-protocols awareness): every client's latest state, by clock.
public struct CollabAwareness: Sendable {
    public struct Entry: Equatable, Sendable {
        public var clock: Int
        public var state: JSONValue
        public var updatedAt: Date
    }

    /// Remote states not renewed for this long are dropped (`outdatedTimeout`).
    public static let outdatedTimeout: TimeInterval = 30

    public let clientID: UInt64
    public private(set) var states: [UInt64: Entry] = [:]
    private var clocks: [UInt64: Int] = [:]
    public private(set) var localClock = 0

    public init(clientID: UInt64) { self.clientID = clientID }

    /// `applyAwarenessUpdate`: newer clocks win; a null state removes the client.
    public mutating func apply(_ update: [UInt8], now: Date = Date()) throws {
        var decoder = Lib0Decoder(update)
        for _ in 0..<(try decoder.readVarUIntAsInt()) {
            let client = try decoder.readVarUInt()
            let clock = try decoder.readVarUIntAsInt()
            let json = try decoder.readVarString()
            let state = (try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))) ?? .null
            guard client != clientID else { continue }
            let current = clocks[client] ?? 0
            guard current < clock || (current == clock && state == .null && states[client] != nil) else { continue }
            clocks[client] = clock
            if state == .null {
                states[client] = nil
            } else {
                states[client] = Entry(clock: clock, state: state, updatedAt: now)
            }
        }
    }

    /// Drops remote states that were not renewed in time.
    public mutating func expire(now: Date = Date()) {
        states = states.filter { now.timeIntervalSince($0.value.updatedAt) < Self.outdatedTimeout }
    }

    public mutating func removeAll() {
        states.removeAll()
    }

    /// An update announcing this client's state, or that it left (`nil`).
    public mutating func localUpdate(_ state: JSONValue?) -> [UInt8] {
        localClock += 1
        var encoder = Lib0Encoder()
        encoder.writeVarUInt(1)
        encoder.writeVarUInt(clientID)
        encoder.writeVarUInt(localClock)
        encoder.writeVarString(Self.jsonString(state ?? .null))
        return encoder.bytes
    }

    static func jsonString(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    /// Who else is here, as the web lists them: people and agents with a
    /// name, once each, editing if any of their clients has a caret.
    public var collaborators: [DocCollaborator] {
        var result: [DocCollaborator] = []
        for (client, entry) in states.sorted(by: { $0.key < $1.key }) {
            guard let user = entry.state["user"], case .string(let name)? = user["name"], !name.isEmpty,
                case .string(let id)? = user["id"], !id.isEmpty
            else { continue }
            let kind: ActorType = user["kind"] == .string("agent") ? .agent : .member
            let editing = entry.state["cursor"].map { $0 != .null } ?? false
            var color: String?
            if case .string(let value)? = user["color"] { color = value }
            if let index = result.firstIndex(where: { $0.kind == kind && $0.id == id }) {
                if editing && !result[index].isEditing { result[index].isEditing = true }
                continue
            }
            result.append(DocCollaborator(clientID: client, id: id, name: name, kind: kind, color: color, isEditing: editing))
        }
        return result
    }
}

/// Someone else in a doc's live session.
public struct DocCollaborator: Identifiable, Hashable, Sendable {
    public var clientID: UInt64
    public var id: String
    public var name: String
    public var kind: ActorType
    /// Their caret colour, `#rrggbb`.
    public var color: String?
    /// Has a caret in the doc, as opposed to only having it open.
    public var isEditing: Bool

    public init(clientID: UInt64, id: String, name: String, kind: ActorType, color: String?, isEditing: Bool) {
        self.clientID = clientID
        self.id = id
        self.name = name
        self.kind = kind
        self.color = color
        self.isEditing = isEditing
    }
}

/// The caret colour the web gives a user (`colorFor` in doc-live-session.ts).
public func collabColor(for id: String) -> String {
    let colors = ["#2563eb", "#db2777", "#059669", "#d97706", "#7c3aed", "#0891b2", "#dc2626", "#4f46e5"]
    var hash: Int32 = 0
    for scalar in id.unicodeScalars {
        let unit = String(scalar).utf16.first ?? 0
        hash = hash &* 31 &+ Int32(unit)
    }
    let index = Int(hash.magnitude % UInt32(colors.count))
    return colors[index]
}
