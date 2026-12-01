import Foundation
import Testing

@testable import MulticaKit

/// Byte fixtures produced by the real yjs 13.6, y-protocols, lib0 and the
/// editor's own Markdown codec (`scripts/collab-fixtures`).
struct YjsFixtures: Decodable {
    struct Case: Decodable {
        var name: String
        var updates: [String]
        var json: JSONValue
        var markdown: String
        var epoch: String?
        var stateVector: [String: Int]
    }

    struct Lib0: Decodable {
        struct Number: Decodable {
            var value: Double
            var hex: String
        }
        struct Text: Decodable {
            var value: String
            var hex: String
        }
        struct AnyValue: Decodable {
            var label: String
            var json: JSONValue
            var hex: String
        }
        var varUints: [Number]
        var varInts: [Number]
        var strings: [Text]
        var anys: [AnyValue]
    }

    var cases: [Case]
    var lib0: Lib0
    var messages: [String: JSONValue]

    static let shared: YjsFixtures = {
        let data = try! Fixture.data("yjs")
        return try! JSONDecoder().decode(YjsFixtures.self, from: data)
    }()

    func message(_ key: String) -> [UInt8] {
        guard case .string(let hex)? = messages[key] else { return [] }
        return bytes(hex)
    }
}

func bytes(_ hex: String) -> [UInt8] {
    var result: [UInt8] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2)
        result.append(UInt8(hex[index..<next], radix: 16)!)
        index = next
    }
    return result
}

@Suite("lib0 encoding")
struct Lib0Tests {
    let fixtures = YjsFixtures.shared.lib0

    @Test func varUIntsRoundTrip() throws {
        for number in fixtures.varUints {
            var encoder = Lib0Encoder()
            encoder.writeVarUInt(UInt64(number.value))
            #expect(encoder.bytes == bytes(number.hex), "\(number.value)")
            var decoder = Lib0Decoder(bytes(number.hex))
            #expect(try decoder.readVarUInt() == UInt64(number.value))
        }
    }

    @Test func varIntsRoundTrip() throws {
        for number in fixtures.varInts {
            var encoder = Lib0Encoder()
            encoder.writeVarInt(Int64(number.value))
            #expect(encoder.bytes == bytes(number.hex), "\(number.value)")
            var decoder = Lib0Decoder(bytes(number.hex))
            #expect(try decoder.readVarInt() == Int64(number.value))
        }
    }

    @Test func stringsRoundTripAsUTF8() throws {
        for text in fixtures.strings {
            var encoder = Lib0Encoder()
            encoder.writeVarString(text.value)
            #expect(encoder.bytes == bytes(text.hex))
            var decoder = Lib0Decoder(bytes(text.hex))
            #expect(try decoder.readVarString() == text.value)
        }
    }

    @Test func anyValuesDecodeAndReencode() throws {
        for value in fixtures.anys {
            var decoder = Lib0Decoder(bytes(value.hex))
            #expect(try decoder.readAny() == value.json, "\(value.label)")
            #expect(!decoder.hasContent)
            // `undefined` has no JSON twin; everything else re-encodes byte for byte.
            guard value.label != "undefined" else { continue }
            var encoder = Lib0Encoder()
            encoder.writeAny(value.json)
            #expect(encoder.bytes == bytes(value.hex), "\(value.label)")
        }
    }

    @Test func truncatedInputThrows() {
        var decoder = Lib0Decoder([0x80])
        #expect(throws: Lib0Error.unexpectedEnd) { try decoder.readVarUInt() }
        var string = Lib0Decoder([0x05, 0x61])
        #expect(throws: Lib0Error.unexpectedEnd) { try string.readVarString() }
    }
}

@Suite("Yjs replica")
struct YDocumentTests {
    let cases = YjsFixtures.shared.cases

    private func replay(_ fixture: YjsFixtures.Case) throws -> YDocument {
        let doc = YDocument()
        for update in fixture.updates { try doc.apply(update: bytes(update)) }
        return doc
    }

    @Test(arguments: YjsFixtures.shared.cases.map(\.name))
    func convergesOnTheSameDocumentAsYjs(_ name: String) throws {
        let fixture = try #require(cases.first { $0.name == name })
        let doc = try replay(fixture)
        let tree = PMNode.document(from: doc.xmlFragment("default"))
        #expect(tree.json == fixture.json)
        #expect(!doc.hasPending)
        let vector = doc.stateVector
        #expect(vector.count == fixture.stateVector.count)
        for (client, clock) in fixture.stateVector { #expect(vector[UInt64(client)!] == clock) }
        if let epoch = fixture.epoch { #expect(doc.map("meta")["epoch"] == .string(epoch)) }
    }

    @Test(arguments: ["concurrent-bc", "concurrent-cb", "typing-out-of-order", "gc-state", "overlap", "skip-gap", "map-conflict"])
    func rendersTheEditorsMarkdown(_ name: String) throws {
        let fixture = try #require(cases.first { $0.name == name })
        let doc = try replay(fixture)
        #expect(PMNode.document(from: doc.xmlFragment("default")).markdown == fixture.markdown)
    }

    @Test func richDocumentRendersReadableMarkdown() throws {
        let fixture = try #require(cases.first { $0.name == "rich" })
        let markdown = PMNode.document(from: try replay(fixture).xmlFragment("default")).markdown
        // Everything but the table, which the editor pads to column width.
        for line in fixture.markdown.split(separator: "\n") where !line.hasPrefix("|") {
            #expect(markdown.contains(line), "\(line)")
        }
        #expect(markdown.contains("| A | B |"))
        #expect(markdown.contains("| 1 | 2 |"))
    }

    @Test func updatesWaitForWhatTheyDependOn() throws {
        let fixture = try #require(cases.first { $0.name == "skip-gap" })
        let doc = YDocument()
        try doc.apply(update: bytes(fixture.updates[0]))
        #expect(doc.hasPending)
        #expect(PMNode.document(from: doc.xmlFragment("default")).plainText == "one")
        try doc.apply(update: bytes(fixture.updates[1]))
        #expect(!doc.hasPending)
        #expect(PMNode.document(from: doc.xmlFragment("default")).plainText == "one two three")
    }

    @Test func rejectsBytesThatAreNotAnUpdate() {
        #expect(throws: (any Error).self) { try YDocument().apply(update: [0x01, 0x05]) }
    }

    @Test func stateVectorEncodesLikeYjs() throws {
        let vector: [UInt64: Int] = [4242: 1, 7: 300]
        #expect(try yDecodeStateVector(yEncodeStateVector(vector)) == vector)
        #expect(yEncodeStateVector([:]) == [0])
    }
}

@Suite("Hocuspocus protocol")
struct CollabProtocolTests {
    let fixtures = YjsFixtures.shared
    var name: String {
        if case .string(let name)? = fixtures.messages["name"] { return name }
        return ""
    }

    @Test func authenticationMatchesTheProvider() {
        #expect(
            CollabFrame.authentication(name, token: #"{"ticket":"t.s"}"#, version: "multica-ios") == fixtures.message("auth"))
    }

    @Test func decodesServerMessages() throws {
        func message(_ key: String) throws -> CollabMessage {
            let frame = try CollabFrame.decode(fixtures.message(key))
            #expect(frame.documentName == name)
            return frame.message
        }
        #expect(try message("authenticatedReadWrite") == .authenticated(scope: "read-write"))
        #expect(try message("authenticatedReadOnly") == .authenticated(scope: "readonly"))
        #expect(try message("permissionDenied") == .permissionDenied(reason: "permission-denied"))
        #expect(try message("tokenRequest") == .tokenRequest)
        #expect(try message("queryAwareness") == .queryAwareness)
        #expect(try message("syncStatus") == .syncStatus(saved: true))
        #expect(try message("close") == .close(reason: "document-reset"))
        #expect(try message("stateless") == .stateless(#"{"x":1}"#))
        guard case .syncStep2(let update) = try message("syncReplyStep2") else {
            Issue.record("expected a sync step 2")
            return
        }
        guard case .string(let expected)? = fixtures.messages["syncReplyStep2Update"] else { return }
        #expect(update == bytes(expected))
        let doc = YDocument()
        try doc.apply(update: update)
        #expect(doc.map("meta")["epoch"] == .string("e"))
        guard case .update(let pushed) = try message("update") else {
            Issue.record("expected an update")
            return
        }
        #expect(pushed == update)
    }

    @Test func syncStepsMatchYProtocols() throws {
        guard case .syncStep1(let vector) = try CollabFrame.decode(fixtures.message("syncStep1")).message else {
            Issue.record("expected a sync step 1")
            return
        }
        #expect(try yDecodeStateVector(vector) == [4242: 1])
        #expect(CollabFrame.syncStep1(name, stateVector: vector) == fixtures.message("syncStep1"))
        // What a replica with nothing of its own answers: an empty update.
        #expect(CollabFrame.syncStep2(name, update: yEmptyUpdate) == fixtures.message("emptySyncStep2"))
    }

    @Test func awarenessMatchesYProtocols() throws {
        guard case .awareness(let update) = try CollabFrame.decode(fixtures.message("awareness")).message else {
            Issue.record("expected awareness")
            return
        }
        var awareness = CollabAwareness(clientID: 1)
        try awareness.apply(update)
        #expect(
            awareness.collaborators == [
                DocCollaborator(clientID: 31337, id: "u-1", name: "Ann", kind: .member, color: "#2563eb", isEditing: false)
            ])
        guard case .awareness(let removal) = try CollabFrame.decode(fixtures.message("awarenessRemoval")).message else { return }
        try awareness.apply(removal)
        #expect(awareness.collaborators.isEmpty)

        // Our own announcement in the same shape y-protocols reads.
        var ours = CollabAwareness(clientID: 31337)
        let state: JSONValue = ["user": ["color": "#2563eb", "id": "u-1", "kind": "member", "name": "Ann"]]
        let announced = ours.localUpdate(state)
        var reader = CollabAwareness(clientID: 2)
        try reader.apply(announced)
        #expect(reader.collaborators.map(\.name) == ["Ann"])
        #expect(CollabFrame.awareness(name, update: update).count == fixtures.message("awareness").count)
    }

    @Test func awarenessKeepsNewestStateAndExpiresStaleOnes() throws {
        var awareness = CollabAwareness(clientID: 1)
        func update(_ client: UInt64, _ clock: Int, _ json: String) -> [UInt8] {
            var encoder = Lib0Encoder()
            encoder.writeVarUInt(1)
            encoder.writeVarUInt(client)
            encoder.writeVarUInt(clock)
            encoder.writeVarString(json)
            return encoder.bytes
        }
        let start = Date(timeIntervalSince1970: 1000)
        try awareness.apply(update(5, 2, #"{"user":{"name":"Bo","id":"u2"},"cursor":{"head":1}}"#), now: start)
        try awareness.apply(update(5, 1, #"{"user":{"name":"Old","id":"u2"}}"#), now: start)
        try awareness.apply(update(6, 1, #"{"user":{"name":"Bo","id":"u2"}}"#), now: start)
        try awareness.apply(update(7, 1, #"{"user":{"name":"Agent","id":"a1","kind":"agent"}}"#), now: start)
        try awareness.apply(update(8, 1, #"{}"#), now: start)
        #expect(awareness.collaborators.map(\.name) == ["Bo", "Agent"])
        #expect(awareness.collaborators.first?.isEditing == true)
        #expect(awareness.collaborators.last?.kind == .agent)
        awareness.expire(now: start.addingTimeInterval(31))
        #expect(awareness.collaborators.isEmpty)
    }

    @Test func colorsMatchTheWeb() {
        // colorFor() in doc-live-session.ts.
        #expect(collabColor(for: "") == "#2563eb")
        #expect(collabColor(for: "a") == "#db2777")
        #expect(collabColor(for: "b") == "#059669")
        #expect(collabColor(for: "0c3a1b2e-0000-4000-8000-000000000001") == "#059669")
    }
}
