import Foundation
import Testing

@testable import MulticaKit

private func docSummaryJSON(_ id: String, folder: String? = nil, title: String = "Doc", revision: Int = 3, versions: Int = 2) -> String {
    let folderValue = folder.map { #""\#($0)""# } ?? "null"
    return #"""
        {"id":"\#(id)","workspace_id":"ws-1","folder_id":\#(folderValue),"title":"\#(title)","revision":\#(revision),"version_count":\#(versions),
         "created_by_type":"member","created_by_id":"u1","updated_by_type":"agent","updated_by_id":"ag1",
         "created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-28T08:00:00Z"}
        """#
}

private func docJSON(_ id: String = "d1", title: String = "Runbook", content: String = "# Hello", revision: Int = 3, versions: Int = 2)
    -> String
{
    let summary = docSummaryJSON(id, title: title, revision: revision, versions: versions)
    return String(summary.dropLast()) + #","content":"\#(content)"}"#
}

private let treeJSON = #"""
    {"folders":[
      {"id":"f1","workspace_id":"ws-1","parent_id":null,"title":"Engineering","created_by_type":"member","created_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"},
      {"id":"f2","workspace_id":"ws-1","parent_id":"f1","title":"Runbooks","created_by_type":"member","created_by_id":"u2","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}],
     "docs":[\#(docSummaryJSON("d1", folder: "f2", title: "Deploy")),\#(docSummaryJSON("d2", title: "Welcome"))]}
    """#

@Suite("Doc models")
struct DocModelTests {
    @Test func treeDecodesFoldersAndDocs() throws {
        let tree = try JSONDecoder.multica.decode(DocTree.self, from: Data(treeJSON.utf8))
        #expect(tree.folders.map(\.id) == ["f1", "f2"])
        #expect(tree.folders[1].parentID == "f1")
        #expect(tree.docs[0].folderID == "f2")
        #expect(tree.docs[0].updatedByType == .agent)
        #expect(tree.docs[0].versionCount == 2)
    }

    @Test func docRequiresContentAndRevision() throws {
        let doc = try JSONDecoder.multica.decode(Doc.self, from: Data(docJSON().utf8))
        #expect(doc.content == "# Hello")
        #expect(doc.revision == 3)
        let noContent = docSummaryJSON("d1")
        #expect(throws: (any Error).self) { try JSONDecoder.multica.decode(Doc.self, from: Data(noContent.utf8)) }
        let noRevision = #"{"id":"d","title":"x","content":""}"#
        #expect(throws: (any Error).self) { try JSONDecoder.multica.decode(Doc.self, from: Data(noRevision.utf8)) }
    }

    @Test func versionPeopleFallBackToAuthor() throws {
        let json = #"""
            {"versions":[
             {"doc_id":"d1","number":1,"title":"A","author_type":"member","author_id":"u1","message":"","action":"create","action_ref":null,"contributors":[],"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"},
             {"doc_id":"d1","number":2,"title":"B","author_type":"agent","author_id":"ag1","message":"Tidy","action":"mystery","contributors":[{"type":"agent","id":"ag1"},{"type":"member","id":"u2"}],"created_at":"2026-11-02T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}]}
            """#
        struct List: Decodable { var versions: [DocVersion] }
        let versions = try JSONDecoder.multica.decode(List.self, from: Data(json.utf8)).versions
        #expect(versions[0].people == [ActorRef(type: .member, id: "u1")])
        #expect(versions[1].people.count == 2)
        #expect(versions[1].action == "mystery")
        #expect(versions[0].content == nil)
    }

    @Test func deletePermissionsMirrorServerRule() {
        let owners = ["ag1": "u1"]
        func can(_ type: ActorType, _ id: String, _ role: MemberRole?) -> Bool {
            DocPermissions.canDelete(createdByType: type, createdByID: id, userID: "u1", role: role) { owners[$0] }
        }
        #expect(can(.member, "u9", .owner))
        #expect(can(.member, "u9", .admin))
        #expect(can(.member, "u1", .member))
        #expect(!can(.member, "u9", .member))
        #expect(can(.agent, "ag1", .member))
        #expect(!can(.agent, "ag2", .member))
        #expect(!can(.member, "u1", .guest))
        #expect(!can(.member, "u1", nil))
    }
}

@MainActor
@Suite("Docs stores")
struct DocsStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private func treeStore(_ transport: MockTransport) -> DocsTreeStore {
        transport.respond("GET", "/api/docs", json: treeJSON)
        return DocsTreeStore(api: APIClient(server: server, transport: transport))
    }

    @Test func treeGroupsByFolderAndWalksAncestry() async {
        let store = treeStore(MockTransport())
        await store.refresh()
        #expect(store.folders(in: nil).map(\.id) == ["f1"])
        #expect(store.folders(in: "f1").map(\.id) == ["f2"])
        #expect(store.docs(in: nil).map(\.id) == ["d2"])
        #expect(store.docs(in: "f2").map(\.id) == ["d1"])
        #expect(store.ancestry(of: "f2").map(\.id) == ["f1", "f2"])
        #expect(store.outline().map(\.depth) == [0, 1])
        #expect(store.outline(excluding: "f1").isEmpty)
        #expect(!store.canMove(folder: "f1", to: "f2"))
        #expect(store.canMove(folder: "f2", to: nil))
    }

    @Test func forbiddenTreeMeansDocsUnavailable() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs", status: 403, json: #"{"error":"Docs is not enabled","code":"docs_disabled"}"#)
        let store = DocsTreeStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        #expect(store.isUnavailable)
    }

    @Test func moveToTopLevelSendsExplicitNull() async throws {
        let transport = MockTransport()
        let store = treeStore(transport)
        await store.refresh()
        transport.respond("POST", "/api/docs/d1/move", json: docSummaryJSON("d1", title: "Deploy"))

        await store.move(doc: store.summary(id: "d1")!, to: nil)

        let request = try #require(transport.sentRequests.last { $0.url?.path == "/api/docs/d1/move" })
        #expect(request.jsonBody == ["folder_id": .null])
        #expect(store.docs(in: nil).map(\.id).sorted() == ["d1", "d2"])
    }

    @Test func folderCannotMoveIntoItsOwnChild() async {
        let transport = MockTransport()
        let store = treeStore(transport)
        await store.refresh()
        await store.move(folder: store.folder(id: "f1")!, to: "f2")
        #expect(store.mutationError != nil)
        #expect(!transport.sentRequests.contains { $0.url?.path == "/api/doc-folders/f1/move" })
    }

    @Test func realtimePatchesTreeInPlace() async {
        let store = treeStore(MockTransport())
        await store.refresh()
        let newer = Data(#"{"doc":\#(docSummaryJSON("d2", title: "Welcome!", revision: 9)),"version":3}"#.utf8)
        await store.apply(RealtimeEvent(type: "doc:updated", payloadData: newer))
        #expect(store.summary(id: "d2")?.title == "Welcome!")

        let older = Data(#"{"doc":\#(docSummaryJSON("d2", title: "Stale", revision: 1))}"#.utf8)
        await store.apply(RealtimeEvent(type: "doc:updated", payloadData: older))
        #expect(store.summary(id: "d2")?.title == "Welcome!")

        await store.apply(RealtimeEvent(type: "doc:deleted", payload: .object(["doc_id": .string("d2")])))
        #expect(store.summary(id: "d2") == nil)
        await store.apply(RealtimeEvent(type: "doc_folder:deleted", payload: .object(["folder_id": .string("f2")])))
        #expect(store.folder(id: "f2") == nil)
    }

    @Test func saveSendsBaseRevisionAndOnlyChangedFields() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1", json: docJSON())
        transport.respond("PATCH", "/api/docs/d1", json: docJSON(content: "# Hello again", revision: 4, versions: 3))
        var changed: DocSummary?
        let store = DocStore(api: APIClient(server: server, transport: transport), docID: "d1") { changed = $0 }
        await store.refresh()

        store.beginEditing()
        store.draftContent = "# Hello again"
        #expect(store.hasUnsavedChanges)
        let ok = await store.save()

        #expect(ok)
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["base_revision"] == .number(3))
        #expect(body["content"] == .string("# Hello again"))
        #expect(body["title"] == nil)
        #expect(!store.isEditing)
        #expect(store.doc.value?.revision == 4)
        #expect(changed?.versionCount == 3)
    }

    @Test func unchangedDraftEndsEditingWithoutRequest() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1", json: docJSON())
        let store = DocStore(api: APIClient(server: server, transport: transport), docID: "d1")
        await store.refresh()
        store.beginEditing()
        await store.save()
        #expect(!store.isEditing)
        #expect(!transport.sentRequests.contains { $0.httpMethod == "PATCH" })
    }

    @Test func conflictKeepsDraftAndOverwriteUsesLatestRevision() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1", json: docJSON())
        transport.respond(
            "PATCH", "/api/docs/d1", status: 409, json: #"{"error":"resource changed since it was loaded","code":"revision_conflict"}"#)
        let store = DocStore(api: APIClient(server: server, transport: transport), docID: "d1")
        await store.refresh()
        store.beginEditing()
        store.draftTitle = "Mine"

        await store.save()
        #expect(store.saveState == .conflict)
        #expect(store.isEditing)
        #expect(store.draftTitle == "Mine")

        transport.respond("GET", "/api/docs/d1", json: docJSON(title: "Theirs", revision: 5))
        transport.respond("PATCH", "/api/docs/d1", json: docJSON(title: "Mine", revision: 6))
        let ok = await store.overwrite()
        #expect(ok)
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["base_revision"] == .number(5))
        #expect(store.doc.value?.title == "Mine")
    }

    @Test func remoteSaveWhileEditingRaisesNoticeInsteadOfReloading() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/docs/d1", json: docJSON())
        let store = DocStore(api: APIClient(server: server, transport: transport), docID: "d1")
        await store.refresh()
        store.beginEditing()
        store.draftContent = "draft"
        let event = Data(#"{"doc":\#(docSummaryJSON("d1", revision: 7))}"#.utf8)
        await store.apply(RealtimeEvent(type: "doc:updated", payloadData: event))
        #expect(store.hasRemoteChanges)
        #expect(store.draftContent == "draft")
        #expect(store.doc.value?.revision == 3)
    }

    @Test func historyRestoresWithActionRefAndOffersRestoreExceptCurrent() async throws {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/docs/d1/versions",
            json: #"""
                {"versions":[
                 {"doc_id":"d1","number":1,"title":"A","author_type":"member","author_id":"u1","action":"create","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"},
                 {"doc_id":"d1","number":2,"title":"B","author_type":"member","author_id":"u1","action":"edit","created_at":"2026-11-02T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}]}
                """#)
        transport.respond(
            "GET", "/api/docs/d1/versions/1",
            json:
                #"{"doc_id":"d1","number":1,"title":"A","author_type":"member","author_id":"u1","action":"create","content":"old","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}"#
        )
        transport.respond("PATCH", "/api/docs/d1", json: docJSON(title: "A", content: "old", revision: 4, versions: 3))
        let api = APIClient(server: server, transport: transport)
        let history = DocHistoryStore(api: api, docID: "d1")
        let doc = try JSONDecoder.multica.decode(Doc.self, from: Data(docJSON().utf8))

        await history.refresh()
        #expect(history.versions.value?.map(\.number) == [2, 1])
        #expect(!history.canRestore(2, current: doc))
        #expect(history.canRestore(1, current: doc))
        #expect(await history.load(1)?.content == "old")

        let restored = await history.restore(1, on: doc)
        #expect(restored?.content == "old")
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body == ["base_revision": .number(3), "action": .string("restore"), "action_ref": .number(1)])
    }

    @Test func serverInfoReadsDocsFlag() throws {
        let on = try JSONDecoder.multica.decode(ServerInfo.self, from: Data(#"{"feature_flags":{"docs_v1":true}}"#.utf8))
        #expect(on.docsEnabled)
        let off = try JSONDecoder.multica.decode(ServerInfo.self, from: Data(#"{}"#.utf8))
        #expect(!off.docsEnabled)
    }
}
