import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)
private let docName = "doc:0c3a1b2e-0000-4000-8000-000000000001"

/// A scripted binary socket: the test plays the collaboration service.
final class MockCollabSocket: CollabSocket, @unchecked Sendable {
    private let lock = NSLock()
    private var inbox: [[UInt8]] = []
    private var waiters: [CheckedContinuation<[UInt8], any Error>] = []
    private var closed = false
    private var sentFrames: [[UInt8]] = []

    func push(_ frame: [UInt8]) {
        lock.lock()
        if let waiter = waiters.first {
            waiters.removeFirst()
            lock.unlock()
            waiter.resume(returning: frame)
        } else {
            inbox.append(frame)
            lock.unlock()
        }
    }

    var sent: [CollabFrame] { lock.withLock { sentFrames }.compactMap { try? CollabFrame.decode($0) } }
    var sentBytes: [[UInt8]] { lock.withLock { sentFrames } }
    var isClosed: Bool { lock.withLock { closed } }

    func send(_ bytes: [UInt8]) async throws {
        try lock.withLock {
            if closed { throw URLError(.networkConnectionLost) }
            sentFrames.append(bytes)
        }
    }

    func receive() async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if closed {
                lock.unlock()
                continuation.resume(throwing: URLError(.networkConnectionLost))
            } else if !inbox.isEmpty {
                let frame = inbox.removeFirst()
                lock.unlock()
                continuation.resume(returning: frame)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    func close() {
        lock.lock()
        closed = true
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for waiter in pending { waiter.resume(throwing: URLError(.networkConnectionLost)) }
    }
}

final class MockCollabConnector: CollabSocketConnector, @unchecked Sendable {
    private let lock = NSLock()
    private var sockets: [MockCollabSocket] = []
    private var urls: [URL] = []

    func connect(to url: URL) -> any CollabSocket {
        let socket = MockCollabSocket()
        lock.withLock {
            sockets.append(socket)
            urls.append(url)
        }
        return socket
    }

    var all: [MockCollabSocket] { lock.withLock { sockets } }
    var dialed: [URL] { lock.withLock { urls } }
}

private func frame(_ message: (inout Lib0Encoder) -> Void) -> [UInt8] {
    var encoder = Lib0Encoder()
    encoder.writeVarString(docName)
    message(&encoder)
    return encoder.bytes
}

private func syncStep2(_ update: [UInt8]) -> [UInt8] {
    frame {
        $0.writeVarUInt(0)
        $0.writeVarUInt(1)
        $0.writeVarUInt8Array(update)
    }
}

private func update(_ update: [UInt8]) -> [UInt8] {
    frame {
        $0.writeVarUInt(0)
        $0.writeVarUInt(2)
        $0.writeVarUInt8Array(update)
    }
}

private func close(_ reason: String) -> [UInt8] {
    frame {
        $0.writeVarUInt(7)
        $0.writeVarString(reason)
    }
}

private let tokenRequest = frame {
    $0.writeVarUInt(2)
    $0.writeVarUInt(0)
}

private let serverSyncStep1 = frame {
    $0.writeVarUInt(0)
    $0.writeVarUInt(0)
    $0.writeVarUInt8Array([0])
}

private func ticketJSON(_ token: String = "t1") -> String {
    #"{"enabled":true,"token":"\#(token)","document":"\#(docName)","expires_at":"2026-11-28T12:00:00Z"}"#
}

@MainActor
private func waitOnMain(timeout: Duration = .seconds(3), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Timed out waiting for condition")
}

private func fixture(_ name: String) -> YjsFixtures.Case {
    YjsFixtures.shared.cases.first { $0.name == name }!
}

@MainActor
@Suite("Doc live session")
struct DocLiveSessionTests {
    private func makeSession(_ transport: MockTransport, _ connector: MockCollabConnector) -> DocLiveSession {
        var backoff = ReconnectBackoff()
        backoff.base = .milliseconds(1)
        backoff.cap = .milliseconds(5)
        return DocLiveSession(
            api: APIClient(server: server, transport: transport), docID: "d1", userID: "u-me", userName: "Me", connector: connector,
            backoff: backoff, clientID: 4242)
    }

    @Test func joinsAsAReaderAndFollowsOthersEdits() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: ticketJSON())
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        let task = Task { await session.run() }
        defer { task.cancel() }

        try await waitOnMain { connector.all.first?.sent.count == 3 }
        let socket = try #require(connector.all.first)
        #expect(connector.dialed.first?.absoluteString == "wss://api.example.com/collab")
        let ticketBody = try #require(transport.sentRequests.first { $0.url?.path == "/api/docs/d1/collab-ticket" }?.jsonBody)
        #expect(ticketBody["state"] == .bool(true))
        // Token first, then sync step 1 and our presence, as the provider does.
        let sent = socket.sent
        #expect(sent[0].message == .unknown(type: 0) || sent[0].documentName == docName)
        #expect(socket.sentBytes[0] == CollabFrame.authentication(docName, token: #"{"ticket":"t1"}"#, version: "multica-ios"))
        #expect(sent[1].message == .syncStep1(stateVector: [0]))
        guard case .awareness(let presence) = sent[2].message else {
            Issue.record("expected presence")
            return
        }
        var reader = CollabAwareness(clientID: 1)
        try reader.apply(presence)
        #expect(reader.collaborators.map(\.name) == ["Me"])
        #expect(reader.collaborators.first?.color == collabColor(for: "u-me"))

        // The server's doc arrives; its own sync step 1 gets an empty answer.
        let typing = fixture("typing-out-of-order")
        socket.push(
            frame {
                $0.writeVarUInt(2)
                $0.writeVarUInt(2)
                $0.writeVarString("read-write")
            })
        socket.push(syncStep2(bytes(typing.updates[0])))
        socket.push(serverSyncStep1)
        try await waitOnMain { session.isLive && socket.sent.count == 4 }
        #expect(session.markdown == "Hello world")
        #expect(socket.sent[3].message == .syncStep2(update: yEmptyUpdate))

        // Others type: updates out of order still land.
        for raw in typing.updates.dropFirst() { socket.push(update(bytes(raw))) }
        try await waitOnMain { session.markdown == typing.markdown }
        #expect(session.remoteChangeCount > 0)
        #expect(session.renderedText?.text == "Oh, Hello cruel brave !\nAdded by C")

        // Presence of others.
        socket.push(YjsFixtures.shared.message("awareness"))
        try await waitOnMain { session.collaborators.map(\.name) == ["Ann"] }

        // Nothing this session sent carries document content.
        for frame in socket.sent {
            switch frame.message {
            case .update: Issue.record("sent an update")
            case .syncStep2(let update): #expect(update == yEmptyUpdate)
            default: break
            }
        }
    }

    @Test func answersTokenRequestsWithAFreshTicket() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: ticketJSON())
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitOnMain { connector.all.first?.sent.count == 3 }
        let socket = try #require(connector.all.first)
        socket.push(syncStep2(bytes(fixture("rich").updates[0])))
        try await waitOnMain { session.isLive }

        transport.respond("POST", "/api/docs/d1/collab-ticket", json: ticketJSON("t2"))
        socket.push(tokenRequest)
        // The epoch names the copy of the doc this replica holds.
        let expected = CollabFrame.authentication(docName, token: #"{"epoch":"epoch-rich","ticket":"t2"}"#, version: "multica-ios")
        try await waitOnMain { socket.sentBytes.contains(expected) }
        #expect(connector.all.count == 1)
    }

    @Test func startsOverWhenTheServerRebuiltTheDoc() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: ticketJSON())
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitOnMain { connector.all.first?.sent.count == 3 }
        let first = try #require(connector.all.first)
        first.push(syncStep2(bytes(fixture("rich").updates[0])))
        try await waitOnMain { session.isLive }

        first.push(close("document-reset"))
        try await waitOnMain { connector.all.count == 2 && connector.all[1].sent.count == 3 }
        #expect(first.isClosed)
        let second = connector.all[1]
        // A fresh replica: no epoch in the token, an empty state vector.
        #expect(second.sentBytes[0] == CollabFrame.authentication(docName, token: #"{"ticket":"t1"}"#, version: "multica-ios"))
        #expect(second.sent[1].message == .syncStep1(stateVector: [0]))
        second.push(syncStep2(bytes(fixture("overlap").updates[1])))
        try await waitOnMain { session.markdown == fixture("overlap").markdown }
    }

    @Test func reconnectsAfterADrop() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: ticketJSON())
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitOnMain { connector.all.first?.sent.count == 3 }
        connector.all[0].push(syncStep2(bytes(fixture("rich").updates[0])))
        try await waitOnMain { session.isLive }
        connector.all[0].close()
        try await waitOnMain { connector.all.count == 2 && connector.all[1].sent.count == 3 }
        // It asks only for what it lacks.
        guard case .syncStep1(let vector) = connector.all[1].sent[1].message else {
            Issue.record("expected sync step 1")
            return
        }
        #expect(try yDecodeStateVector(vector).isEmpty == false)
    }

    @Test func staysOffWhenLiveEditingIsOff() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: #"{"enabled":false}"#)
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        await session.run()
        #expect(session.status == .unavailable)
        #expect(connector.all.isEmpty)
    }

    @Test func permissionDeniedEndsTheSession() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: ticketJSON())
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        let task = Task { await session.run() }
        try await waitOnMain { connector.all.first?.sent.count == 3 }
        connector.all[0].push(YjsFixtures.shared.message("permissionDenied"))
        await task.value
        #expect(session.status == .unavailable)
    }

    @Test func seedsFromTheSavedStateBeforeSyncing() async throws {
        let transport = MockTransport()
        let state = Data(bytes(fixture("rich").updates[0])).base64EncodedString()
        transport.respond(
            "POST", "/api/docs/d1/collab-ticket",
            json: #"{"enabled":true,"token":"t1","document":"\#(docName)","expires_at":"2026-11-28T12:00:00Z","state":"\#(state)"}"#)
        let connector = MockCollabConnector()
        let session = makeSession(transport, connector)
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitOnMain { connector.all.first?.sent.count == 3 }
        #expect(session.markdown?.hasPrefix("# Title") == true)
        #expect(!session.isLive)
        let token = CollabFrame.authentication(docName, token: #"{"epoch":"epoch-rich","ticket":"t1"}"#, version: "multica-ios")
        #expect(connector.all[0].sentBytes[0] == token)
    }
}

@MainActor
@Suite("Doc discussions")
struct DocCommentsStoreTests {
    private func comment(
        _ id: String, parent: String? = nil, author: String = "u-me", quote: String = "", resolved: Bool = false, at minute: Int
    ) -> String {
        let parentValue = parent.map { #""\#($0)""# } ?? "null"
        let resolvedValue = resolved ? #""2026-11-28T10:00:00Z""# : "null"
        return #"""
            {"id":"\#(id)","doc_id":"d1","parent_id":\#(parentValue),"author_type":"member","author_id":"\#(author)","content":"Comment \#(id)",
             "anchor_quote":"\#(quote)","anchor_prefix":"","anchor_suffix":"","resolved_at":\#(resolvedValue),"resolved_by_type":null,"resolved_by_id":null,
             "created_at":"2026-11-28T09:0\#(minute):00Z","updated_at":"2026-11-28T09:0\#(minute):00Z"}
            """#
    }

    private func makeStore(_ transport: MockTransport) -> DocCommentsStore {
        DocCommentsStore(api: APIClient(server: server, transport: transport), docID: "d1", userID: "u-me")
    }

    private func listJSON(_ comments: [String]) -> String { #"{"comments":[\#(comments.joined(separator: ","))]}"# }

    @Test func groupsDiscussionsAndSplitsResolved() async {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/docs/d1/comments",
            json: listJSON([
                comment("r2", quote: "second", resolved: true, at: 3), comment("x1", parent: "r1", author: "u-2", at: 2),
                comment("r1", quote: "first", at: 1), comment("orphan", parent: "gone", at: 4), #"{"broken":true}"#,
            ]))
        let store = makeStore(transport)
        await store.refresh()
        #expect(store.threads.map(\.id) == ["r1", "r2"])
        #expect(store.thread("r1")?.replies.map(\.id) == ["x1"])
        #expect(store.openThreads.map(\.id) == ["r1"])
        #expect(store.resolvedThreads.map(\.id) == ["r2"])
        #expect(store.canDelete(store.thread("r1")!.root))
        #expect(!store.canDelete(store.thread("r1")!.replies[0]))
        let text = DocRenderedText(markdown: "The first point.\n\nAnother.")
        #expect(store.missingThreadIDs(in: text) == ["r2"])
    }

    @Test func startsAnchoredDiscussionsAndReplies() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1/comments", json: listJSON([]))
        transport.respond("POST", "/api/docs/d1/comments", status: 201, json: comment("r9", quote: "brave", at: 5))
        let store = makeStore(transport)
        await store.refresh()
        let text = DocRenderedText(markdown: "# Hello\n\nHello **brave** world")
        let anchor = try #require(DocAnchor(selecting: 12..<17, in: text.text))
        #expect(anchor.quote == "brave")
        #expect(anchor.prefix == "Hello\nHello ")
        #expect(anchor.suffix == " world")
        let id = await store.startDiscussion(on: anchor, content: "  Why brave?  ")
        #expect(id == "r9")
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "POST" }?.jsonBody)
        #expect(body["content"] == .string("Why brave?"))
        #expect(body["anchor_quote"] == .string("brave"))
        #expect(body["anchor_prefix"] == .string("Hello\nHello "))
        #expect(body["parent_id"] == nil)
        #expect(store.threads.map(\.id) == ["r9"])

        transport.respond("POST", "/api/docs/d1/comments", status: 201, json: comment("x9", parent: "r9", at: 6))
        await store.reply(to: "r9", content: "Because.")
        let reply = try #require(transport.sentRequests.last { $0.httpMethod == "POST" }?.jsonBody)
        #expect(reply["parent_id"] == .string("r9"))
        #expect(reply["anchor_quote"] == nil)
        #expect(store.thread("r9")?.replies.map(\.id) == ["x9"])
        #expect(await store.startDiscussion(on: DocAnchor(quote: "  "), content: "x") == nil)
    }

    @Test func resolveIsOptimisticAndRollsBack() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1/comments", json: listJSON([comment("r1", quote: "q", at: 1)]))
        transport.respond("POST", "/api/docs/d1/comments/r1/resolve", status: 500, json: #"{"error":"failed to update comment"}"#)
        let store = makeStore(transport)
        await store.refresh()
        await store.setResolved("r1", true)
        #expect(store.thread("r1")?.isResolved == false)
        #expect(store.mutationError == "failed to update comment")

        transport.respond("POST", "/api/docs/d1/comments/r1/resolve", json: comment("r1", quote: "q", resolved: true, at: 1))
        await store.setResolved("r1", true)
        #expect(store.resolvedThreads.map(\.id) == ["r1"])
        transport.respond("POST", "/api/docs/d1/comments/r1/reopen", json: comment("r1", quote: "q", at: 1))
        await store.setResolved("r1", false)
        #expect(store.openThreads.map(\.id) == ["r1"])
    }

    @Test func deletingTheFirstCommentRemovesTheDiscussion() async {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/docs/d1/comments",
            json: listJSON([comment("r1", quote: "q", at: 1), comment("x1", parent: "r1", at: 2), comment("x2", parent: "r1", at: 3)]))
        transport.respond("DELETE", "/api/docs/d1/comments/x1", status: 204, json: "")
        transport.respond("DELETE", "/api/docs/d1/comments/r1", status: 403, json: #"{"error":"only the author can delete a comment"}"#)
        let store = makeStore(transport)
        await store.refresh()
        await store.delete(store.thread("r1")!.replies[0])
        #expect(store.thread("r1")?.replies.map(\.id) == ["x2"])
        await store.delete(store.thread("r1")!.root)
        // Refused: everything comes back.
        #expect(store.thread("r1")?.replies.map(\.id) == ["x2"])
        #expect(store.mutationError != nil)
        transport.respond("DELETE", "/api/docs/d1/comments/r1", status: 204, json: "")
        await store.delete(store.thread("r1")!.root)
        #expect(store.threads.isEmpty)
    }

    @Test func realtimeChangesOnThisDocRefetch() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1/comments", json: listJSON([]))
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("GET", "/api/docs/d1/comments", json: listJSON([comment("r1", quote: "q", at: 1)]))
        await store.apply(RealtimeEvent(type: "doc_comment:changed", payload: ["doc_id": "other"]))
        #expect(store.threads.isEmpty)
        await store.apply(RealtimeEvent(type: "doc_comment:changed", payload: ["doc_id": "d1", "comment_id": "r1"]))
        #expect(store.threads.map(\.id) == ["r1"])
    }
}

@Suite("Doc anchors")
struct DocAnchorTests {
    @Test func renderedTextMatchesTheEditorsText() throws {
        let markdown = """
            # Plan

            Some **bold** and [a link](https://x.y) with `code` and [@Ann](mention://member/1).
            Second line\\_escaped and snake_case.

            - one
            - [x] done

            > quoted

            ```swift
            let a = 1
            let b = 2
            ```

            ![image](https://cdn/x.png)

            | A | B |
            | --- | --- |
            | 1 | 2 |
            """
        let text = DocRenderedText(markdown: markdown)
        #expect(
            text.text
                == "Plan\nSome bold and a link with code and @Ann.\nSecond line_escaped and snake_case.\none\ndone\nquoted\nlet a = 1\nlet b = 2\nA\nB\n1\n2"
        )
        // A soft line break stays inside its paragraph, as in the editor.
        #expect(text.blocks.count == 10)
        let block = text.blocks[1]
        let anchor = try #require(text.anchor(for: block))
        #expect(anchor.quote == "Some bold and a link with code and @Ann.\nSecond line_escaped and snake_case.")
        #expect(anchor.prefix == "Plan\n")
        #expect(anchor.locate(in: text.text) == block.range.lowerBound)
    }

    @Test func liveDocumentTextMatchesTheMarkdownOne() throws {
        let fixture = YjsFixtures.shared.cases.first { $0.name == "concurrent-bc" }!
        let doc = YDocument()
        for update in fixture.updates { try doc.apply(update: bytes(update)) }
        let live = DocRenderedText(document: PMNode.document(from: doc.xmlFragment("default")))
        #expect(live == DocRenderedText(markdown: fixture.markdown))
    }

    @Test func locatesTheOccurrenceWhoseContextMatches() {
        let text = "alpha beta\ngamma beta\ndelta beta"
        #expect(DocAnchor(quote: "beta", prefix: "gamma ", suffix: "\ndelta").locate(in: text) == 17)
        #expect(DocAnchor(quote: "beta", prefix: "delta ").locate(in: text) == 28)
        #expect(DocAnchor(quote: "gamma").locate(in: text) == 11)
        #expect(DocAnchor(quote: "omega").locate(in: text) == nil)
        // Context is capped at 64 characters each side.
        let long = String(repeating: "x", count: 100) + "QUOTE" + String(repeating: "y", count: 100)
        let anchor = DocAnchor(selecting: 100..<105, in: long)
        #expect(anchor?.prefix.count == 64)
        #expect(anchor?.suffix.count == 64)
        #expect(DocAnchor(selecting: 0..<3, in: "   x") == nil)
    }
}

@MainActor
@Suite("Doc saves with live editing")
struct DocLiveSaveTests {
    private func docJSON(content: String, revision: Int, merged: Bool? = nil) -> String {
        let extra = merged.map { #","merged":\#($0)"# } ?? ""
        return #"""
            {"id":"d1","title":"Runbook","revision":\#(revision),"version_count":2,"created_by_type":"member","created_by_id":"u1",
             "updated_by_type":"member","updated_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-28T08:00:00Z",
             "content":"\#(content)"\#(extra)}
            """#
    }

    @Test func editingStartsFromTheFlushedDocAndSavesAreMerged() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1", json: docJSON(content: "old", revision: 3))
        let store = DocStore(api: APIClient(server: server, transport: transport), docID: "d1")
        await store.refresh()
        transport.respond("GET", "/api/docs/d1", json: docJSON(content: "typed live", revision: 5))
        await store.startEditing()
        let flush = try #require(transport.sentRequests.last { $0.httpMethod == "GET" })
        #expect(flush.url?.query == "flush=true")
        #expect(store.draftContent == "typed live")

        store.draftContent = "typed live, and mine"
        transport.respond("PATCH", "/api/docs/d1", json: docJSON(content: "merged text", revision: 7, merged: true))
        #expect(await store.save())
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["base_revision"] == .number(5))
        #expect(store.lastSaveMerged)
        #expect(store.doc.value?.content == "merged text")
    }

    @Test func overlappingEditsAreRefusedWithTheBlocks() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1", json: docJSON(content: "old", revision: 3))
        let store = DocStore(api: APIClient(server: server, transport: transport), docID: "d1")
        await store.refresh()
        store.beginEditing()
        store.draftContent = "mine"
        transport.respond(
            "PATCH", "/api/docs/d1", status: 409,
            json:
                #"{"error":"the change overlaps edits made since its base revision","code":"doc_merge_conflict","conflicts":[{"current":"theirs","incoming":"mine"}],"actual_revision":9,"content":"theirs"}"#
        )
        #expect(await store.save() == false)
        #expect(store.saveState == .conflict)
        #expect(store.conflict?.kind == .mergeConflict)
        #expect(store.conflict?.conflicts == [DocRevisionConflict.Block(current: "theirs", incoming: "mine")])
        #expect(store.conflict?.actualRevision == 9)
        #expect(store.draftContent == "mine")
    }
}

/// Joins a real Hocuspocus server while a real HocuspocusProvider edits the
/// doc (`scripts/collab-fixtures/e2e.ts`). Skipped unless
/// `MULTICA_COLLAB_E2E_URL` names that server, e.g. `http://127.0.0.1:18095`.
@MainActor
@Suite(
    "Live session against Hocuspocus",
    .enabled(if: ProcessInfo.processInfo.environment["MULTICA_COLLAB_E2E_URL"] != nil))
struct CollabEndToEndTests {
    @Test func followsAWebEditorLive() async throws {
        let url = try #require(ProcessInfo.processInfo.environment["MULTICA_COLLAB_E2E_URL"].flatMap(ServerConfiguration.parse))
        let transport = MockTransport()
        transport.respond("POST", "/api/docs/d1/collab-ticket", json: #"{"enabled":true,"token":"ios","document":"\#(docName)"}"#)
        let session = DocLiveSession(
            api: APIClient(server: url, transport: transport), docID: "d1", userID: "u-ios", userName: "iPhone",
            connector: URLSessionCollabConnector())
        let task = Task { await session.run() }
        defer { task.cancel() }
        try await waitOnMain(timeout: .seconds(10)) { session.isLive }
        #expect(session.markdown?.hasPrefix("# Live doc") == true)
        let start = session.remoteChangeCount
        try await waitOnMain(timeout: .seconds(10)) { session.remoteChangeCount >= start + 3 }
        #expect(session.markdown?.contains("by **web**.") == true)
        try await waitOnMain(timeout: .seconds(10)) { session.collaborators.contains { $0.name == "Web Editor" && $0.isEditing } }
    }
}
