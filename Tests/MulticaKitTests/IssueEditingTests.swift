import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@MainActor
@Suite("Issue editing")
struct IssueEditingTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)
    let issueID = "0b8f0a3e-0000-4000-8000-000000000001"

    private func makeStore(_ transport: MockTransport, user: String = "u-1") async throws -> IssueDetailStore {
        try transport.respond("GET", "/api/issues/\(issueID)", fixture: "issue")
        try transport.respond("GET", "/api/issues/\(issueID)/timeline", fixture: "timeline")
        transport.respond(
            "GET", "/api/issues/\(issueID)/subscribers",
            json: #"[{"issue_id":"x","user_type":"member","user_id":"u-1","reason":"creator"}]"#)
        transport.respond("GET", "/api/issues/\(issueID)/attachments", json: "[]")
        transport.respond(
            "GET", "/api/properties",
            json: #"""
                {"properties":[
                 {"id":"p-2","name":"Notes","type":"text","config":{},"position":2,"archived":false},
                 {"id":"p-1","name":"Platform","type":"select","config":{"options":[{"id":"o-1","name":"iOS","color":"#3b82f6"}]},"position":1,"archived":false},
                 {"id":"p-3","name":"Old","type":"text","config":{},"position":0,"archived":true}],"total":3}
                """#)
        let store = IssueDetailStore(api: APIClient(server: server, transport: transport), issueID: issueID, currentUserID: user)
        await store.refresh()
        return store
    }

    private func requests(_ transport: MockTransport, _ method: String, _ suffix: String) -> [URLRequest] {
        transport.sentRequests.filter { $0.httpMethod == method && ($0.url?.path.hasSuffix(suffix) ?? false) }
    }

    // MARK: Loading

    @Test func refreshLoadsSubscribersAndActiveCatalogInOrder() async throws {
        let store = try await makeStore(MockTransport())
        #expect(store.isSubscribed)
        #expect(store.propertyCatalog.map(\.id) == ["p-1", "p-2"])
        #expect(store.propertyCatalog[0].options.map(\.name) == ["iOS"])
    }

    // MARK: Labels

    @Test func labelToggleAdoptsServerListAndRollsBackOnFailure() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        let bug = IssueLabel(id: "label-2", name: "bug", color: "#ef4444")
        transport.respond(
            "POST", "/api/issues/\(issueID)/labels",
            json: ##"{"labels":[{"id":"label-1","name":"ios","color":"#3b82f6"},{"id":"label-2","name":"bug","color":"#ef4444"}]}"##)
        await store.toggleLabel(bug)
        #expect(store.issue.value?.labels.map(\.id) == ["label-1", "label-2"])
        #expect(requests(transport, "POST", "/labels").last?.jsonBody?["label_id"] == .string("label-2"))

        transport.respond("DELETE", "/api/issues/\(issueID)/labels/label-2", status: 500, json: #"{"message":"nope"}"#)
        await store.toggleLabel(bug)
        #expect(store.issue.value?.labels.map(\.id) == ["label-1", "label-2"])
        #expect(store.mutationError == "nope")
    }

    // MARK: Fields

    @Test func blankTitleIsNotSentAndBlockerEditsUseTheBlockerFields() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        try transport.respond("PUT", "/api/issues/\(issueID)", fixture: "issue")

        await store.setTitle("   ")
        #expect(requests(transport, "PUT", issueID).isEmpty)

        await store.addBlocker("blocker-1")
        await store.removeBlocker("blocker-1")
        let bodies = requests(transport, "PUT", issueID).compactMap(\.jsonBody)
        #expect(bodies.first?["blocked_by"] == .array([.string("blocker-1")]))
        #expect(bodies.last?["remove_blocked_by"] == .array([.string("blocker-1")]))

        await store.addBlocker(issueID)
        #expect(requests(transport, "PUT", issueID).count == 2)
    }

    @Test func updateRequestEncodesStageClearAndPosition() throws {
        var request = UpdateIssueRequest()
        request.stage = .clear
        request.position = 2.5
        let object = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder.multica.encode(request))
        #expect(object["stage"] == .null)
        #expect(object["position"] == .number(2.5))
        #expect(object["blocked_by"] == nil)
    }

    // MARK: Properties

    @Test func emptyPropertyValueUnsetsAndOthersSet() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        let notes = store.propertyCatalog[1]
        transport.respond("PUT", "/api/issues/\(issueID)/properties/p-2", json: #"{"properties":{"p-2":"Hi"}}"#)
        await store.setProperty(notes, to: .string("Hi"))
        #expect(store.issue.value?.properties["p-2"] == .string("Hi"))
        #expect(requests(transport, "PUT", "/properties/p-2").last?.jsonBody?["value"] == .string("Hi"))

        transport.respond("DELETE", "/api/issues/\(issueID)/properties/p-2", json: #"{"properties":{}}"#)
        await store.setProperty(notes, to: .string(""))
        #expect(store.issue.value?.properties.isEmpty == true)
        #expect(requests(transport, "DELETE", "/properties/p-2").count == 1)
    }

    @Test func propertyValueHelpersKeepUnknownReferences() {
        let value: JSONValue = .array([.string("member:u-1"), .string("team:t-9")])
        #expect(IssuePropertyValue.memberIDs(value) == ["u-1"])
        #expect(IssuePropertyValue.hasUnknownActor(value))
        #expect(IssuePropertyValue.toggling(member: "u-2", in: value) == ["member:u-1", "team:t-9", "member:u-2"])
        #expect(IssuePropertyValue.toggling(member: "u-1", in: value) == ["team:t-9"])

        let catalog = [IssuePropertyOption(id: "a", name: "A", color: ""), IssuePropertyOption(id: "b", name: "B", color: "")]
        #expect(IssuePropertyValue.toggling(option: "a", in: .array([.string("b")]), catalog: catalog) == ["a", "b"])
        #expect(IssuePropertyValue.toggling(option: "b", in: .array([.string("b"), .string("gone")]), catalog: catalog) == ["gone"])
        #expect(IssuePropertyValue.number(.string("4")) == 4)
        #expect(!IssuePropertyValue.bool(nil))
    }

    // MARK: Reactions

    @Test func reactionsGroupByCountThenFirstUse() {
        let groups = ReactionGroup.group(
            [("🎉", .member, "u-2"), ("👍", .member, "u-1"), ("👍", .agent, "ag-1"), ("🚀", .member, "u-3")], me: "u-1")
        #expect(groups.map(\.emoji) == ["👍", "🎉", "🚀"])
        #expect(groups[0].count == 2)
        #expect(groups[0].includesMe)
        #expect(!groups[1].includesMe)
    }

    @Test func commentReactionTogglesOptimisticallyAndRollsBack() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        let comment = try #require(store.timeline.first { $0.id == "c-1" })
        let before = comment.reactions.count

        transport.respond("POST", "/api/comments/c-1/reactions", json: "{}")
        await store.toggleReaction("🚀", on: comment)
        let added = try #require(store.timeline.first { $0.id == "c-1" })
        #expect(added.reactions.count == before + 1)
        #expect(store.reactionGroups(for: added).first { $0.emoji == "🚀" }?.includesMe == true)

        transport.respond("DELETE", "/api/comments/c-1/reactions", status: 500, json: #"{"message":"boom"}"#)
        await store.toggleReaction("🚀", on: added)
        #expect(store.timeline.first { $0.id == "c-1" }?.reactions.count == before + 1)
        #expect(requests(transport, "DELETE", "/reactions").last?.jsonBody?["emoji"] == .string("🚀"))
    }

    @Test func issueReactionTogglesOnAndOff() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        transport.respond("POST", "/api/issues/\(issueID)/reactions", json: "{}")
        transport.respond("DELETE", "/api/issues/\(issueID)/reactions", json: "{}")
        await store.toggleIssueReaction("👀")
        #expect(store.issueReactions.map(\.emoji) == ["👀"])
        await store.toggleIssueReaction("👀")
        #expect(store.issueReactions.isEmpty)
        #expect(store.mutationError == nil)
    }

    // MARK: Comments

    @Test func permissionsFollowTheWeb() async throws {
        let store = try await makeStore(MockTransport(), user: "u-1")
        let mine = TimelineEntry(kind: .comment, id: "a", actorType: .member, actorID: "u-1", createdAt: .now)
        let theirs = TimelineEntry(kind: .comment, id: "b", actorType: .member, actorID: "u-2", createdAt: .now)
        let agent = TimelineEntry(kind: .comment, id: "c", actorType: .agent, actorID: "ag-1", createdAt: .now)
        let reply = TimelineEntry(kind: .comment, id: "d", actorType: .member, actorID: "u-1", createdAt: .now, parentID: "a")

        #expect(
            store.permissions(for: mine, role: .member)
                == CommentPermissions(canEdit: true, canDelete: true, canResolve: true, canReact: true))
        #expect(!store.permissions(for: theirs, role: .member).canEdit)
        #expect(!store.permissions(for: theirs, role: .member).canDelete)
        #expect(store.permissions(for: theirs, role: .admin).canEdit)
        #expect(!store.permissions(for: agent, role: .owner).canEdit)
        #expect(store.permissions(for: agent, role: .owner).canDelete)
        #expect(!store.permissions(for: reply, role: .member).canResolve)
        #expect(!store.permissions(for: theirs, role: .guest).canReact)
    }

    @Test func deletingARootWithRepliesLeavesAPlaceholder() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        transport.respond("DELETE", "/api/comments/c-1", status: 204, json: "")
        // The refetch after the delete answers with the server's view.
        transport.respond(
            "GET", "/api/issues/\(issueID)/timeline",
            json: #"""
                [{"type":"comment","id":"c-1","actor_type":"member","actor_id":"u-1","created_at":"2026-11-27T10:00:00Z","content":"","deleted_at":"2026-11-28T10:00:00Z"},
                 {"type":"comment","id":"c-2","actor_type":"member","actor_id":"u-2","created_at":"2026-11-27T11:00:00Z","content":"Reply","parent_id":"c-1"}]
                """#)
        let root = try #require(store.timeline.first { $0.id == "c-1" })
        await store.deleteComment(root)
        #expect(store.timeline.first { $0.id == "c-1" }?.isDeleted == true)
        #expect(store.replies(to: root).count == 1)
        #expect(store.permissions(for: store.timeline[0], role: .owner).canDelete == false)
    }

    @Test func editAndResolveAdoptTheServerComment() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        let comment =
            #"{"id":"c-1","issue_id":"x","author_type":"member","author_id":"u-1","content":"Edited","created_at":"2026-11-27T10:00:00Z","resolved_at":"2026-11-28T10:00:00Z"}"#
        transport.respond("PUT", "/api/comments/c-1", json: comment)
        transport.respond("POST", "/api/comments/c-1/resolve", json: comment)
        let root = try #require(store.timeline.first { $0.id == "c-1" })

        #expect(await store.editComment(root, content: "  Edited  "))
        #expect(store.timeline.first { $0.id == "c-1" }?.content == "Edited")
        #expect(requests(transport, "PUT", "/comments/c-1").last?.jsonBody?["content"] == .string("Edited"))

        await store.setResolved(true, entry: root)
        #expect(store.timeline.first { $0.id == "c-1" }?.resolvedAt != nil)
    }

    // MARK: Subscription, deletion

    @Test func unsubscribeRollsBackOnFailure() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        transport.respond("POST", "/api/issues/\(issueID)/unsubscribe", status: 403, json: #"{"message":"forbidden"}"#)
        await store.setSubscribed(false)
        #expect(store.isSubscribed)
        #expect(store.mutationError == "forbidden")
    }

    @Test func deleteIssueReportsSuccess() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        transport.respond("DELETE", "/api/issues/\(issueID)", status: 204, json: "")
        #expect(await store.deleteIssue())
        #expect(store.isDeleted)
    }

    // MARK: Realtime

    @Test func realtimePatchesLabelsAndPropertiesWithoutRefetching() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        let sent = transport.sentRequests.count

        let labels = Data(##"{"issue_id":"\##(issueID)","labels":[{"id":"label-9","name":"web","color":"#000000"}]}"##.utf8)
        await store.apply(
            RealtimeEvent(
                type: "issue_labels:changed", payload: try JSONDecoder().decode(JSONValue.self, from: labels), payloadData: labels))
        #expect(store.issue.value?.labels.map(\.id) == ["label-9"])

        let properties = Data(#"{"issue_id":"\#(issueID)","properties":{"p-2":"From web"}}"#.utf8)
        await store.apply(
            RealtimeEvent(
                type: "issue_properties:changed", payload: try JSONDecoder().decode(JSONValue.self, from: properties),
                payloadData: properties))
        #expect(store.issue.value?.properties["p-2"] == .string("From web"))
        #expect(transport.sentRequests.count == sent)

        // Another issue's events are ignored.
        await store.apply(RealtimeEvent(type: "comment:created", payload: .object(["issue_id": .string("other")])))
        #expect(transport.sentRequests.count == sent)
    }

    @Test func realtimeCommentAndSubscriberEventsRefetchTheirLists() async throws {
        let transport = MockTransport()
        let store = try await makeStore(transport)
        await store.apply(RealtimeEvent(type: "reaction:added", payload: .object(["issue_id": .string(issueID)])))
        await store.apply(RealtimeEvent(type: "subscriber:removed", payload: .object(["issue_id": .string(issueID)])))
        await store.apply(RealtimeEvent(type: "issue_attachments:changed", payload: .object(["issue_id": .string(issueID)])))
        #expect(requests(transport, "GET", "/timeline").count == 2)
        #expect(requests(transport, "GET", "/subscribers").count == 2)
        #expect(requests(transport, "GET", "/attachments").count == 2)
    }

    @Test func timelineDecodesDeletedPlaceholders() throws {
        let json =
            #"[{"type":"comment","id":"c","actor_type":"member","actor_id":"u","created_at":"2026-11-27T10:00:00Z","deleted_at":"2026-11-28T10:00:00Z"},{"type":"comment","id":"d","actor_type":"member","actor_id":"u","created_at":"2026-11-27T10:00:00Z","deleted":true}]"#
        let entries = try JSONDecoder.multica.decode([TimelineEntry].self, from: Data(json.utf8))
        #expect(entries.map(\.isDeleted) == [true, true])
    }
}

@MainActor
@Suite("Sub-issues")
struct SubIssuesTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private func child(_ id: String, number: Int, stage: Int?, status: IssueStatus = .todo, parent: String? = "parent") -> MulticaKit.Issue
    {
        MulticaKit.Issue(
            id: id, workspaceID: "ws", number: number, identifier: "T-\(number)", title: id, status: status, creatorID: "u",
            parentIssueID: parent, stage: stage, createdAt: .now, updatedAt: .now)
    }

    private func json(_ issues: [MulticaKit.Issue]) throws -> String {
        String(decoding: try JSONEncoder.multica.encode(["issues": issues]), as: UTF8.self)
    }

    @Test func groupsStagesAscendingThenUnstagedByNumber() {
        let groups = SubIssuesStore.group([
            child("c", number: 3, stage: nil), child("b", number: 2, stage: 2), child("a", number: 1, stage: 1),
            child("d", number: 4, stage: 1), child("e", number: 0, stage: nil),
        ])
        #expect(groups.map(\.stage) == [1, 2, nil])
        #expect(groups[0].issues.map(\.id) == ["a", "d"])
        #expect(groups[2].issues.map(\.id) == ["e", "c"])
    }

    @Test func movingARowAdoptsItsNewNeighboursStage() async throws {
        let transport = MockTransport()
        let children = [child("a", number: 1, stage: 1), child("b", number: 2, stage: 2), child("c", number: 3, stage: nil)]
        transport.respond("GET", "/api/issues/parent/children", json: try json(children))
        var moved = children[2]
        moved.stage = 1
        transport.respond("PUT", "/api/issues/c", json: String(decoding: try JSONEncoder.multica.encode(moved), as: UTF8.self))
        let store = SubIssuesStore(api: APIClient(server: server, transport: transport), parentID: "parent")
        await store.refresh()
        #expect(store.progress == 0)

        // Drag the unstaged "c" to just below "a".
        await store.move(fromOffsets: IndexSet(integer: 2), toOffset: 1)
        let body = transport.sentRequests.last { $0.httpMethod == "PUT" }?.jsonBody
        #expect(body?["stage"] == .number(1))
        #expect(store.groups.first?.issues.map(\.id) == ["a", "c"])
    }

    @Test func stageForTopRowFollowsTheRowBelow() {
        let rows = [child("x", number: 9, stage: 3), child("a", number: 1, stage: 1)]
        #expect(SubIssuesStore.stage(forRowAt: 0, in: rows, moving: rows[0]) == 1)
        #expect(SubIssuesStore.stage(forRowAt: 1, in: rows, moving: rows[1]) == 3)
    }

    @Test func realtimeAddsNewChildrenAndDropsReparentedOnes() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/issues/parent/children", json: try json([child("a", number: 1, stage: nil, status: .done)]))
        let store = SubIssuesStore(api: APIClient(server: server, transport: transport), parentID: "parent")
        await store.refresh()
        #expect(store.doneCount == 1)

        func event(_ type: String, _ issue: MulticaKit.Issue) throws -> RealtimeEvent {
            RealtimeEvent(type: type, payloadData: try JSONEncoder.multica.encode(["issue": issue]))
        }
        await store.apply(try event("issue:created", child("b", number: 2, stage: 1)))
        #expect(store.children.count == 2)
        await store.apply(try event("issue:updated", child("a", number: 1, stage: nil, parent: "elsewhere")))
        #expect(store.children.map(\.id) == ["b"])
        await store.apply(RealtimeEvent(type: "issue:deleted", payload: .object(["issue_id": .string("b")])))
        #expect(store.children.isEmpty)
    }
}

@Suite("Mentions and Markdown")
struct MentionsAndMarkdownTests {
    let candidates = [
        MentionCandidate(type: .member, id: "u-1", name: "Dana Designer"),
        MentionCandidate(type: .agent, id: "ag-1", name: "Deploy Agent"),
        MentionCandidate(type: .squad, id: "sq-1", name: "Mobile squad"),
    ]

    @Test func activeQueryNeedsAWordBoundary() {
        #expect(Mentions.activeQuery(in: "Hi @da") == "da")
        #expect(Mentions.activeQuery(in: "@") == "")
        #expect(Mentions.activeQuery(in: "mail me@example.com") == nil)
        #expect(Mentions.activeQuery(in: "Hi @dana ") == nil)
    }

    @Test func suggestionsRankPrefixThenWordThenAgentsFirst() {
        #expect(Mentions.suggestions(for: "d", in: candidates).map(\.id) == ["ag-1", "u-1", "sq-1"])
        #expect(Mentions.suggestions(for: "squad", in: candidates).map(\.id) == ["sq-1"])
        #expect(Mentions.suggestions(for: "", in: candidates).count == 3)
        #expect(Mentions.suggestions(for: "zzz", in: candidates).isEmpty)
    }

    @Test func insertReplacesTheQueryWithAMentionLink() {
        let text = Mentions.insert(candidates[1], into: "Ping @dep")
        #expect(text == "Ping [@Deploy Agent](mention://agent/ag-1) ")
        #expect(Mentions.targets(in: text) == [ActorRef(type: .agent, id: "ag-1")])
        #expect(MentionCandidate(type: .member, id: "x", name: "A [b]").markdown == "[@A (b)](mention://member/x)")
    }

    @Test func boldWrapsAndUnwraps() {
        let wrapped = MarkdownCommand.bold.apply(to: "make it big", selection: 8..<11)
        #expect(wrapped.text == "make it **big**")
        #expect(wrapped.selection == 10..<13)
        let unwrapped = MarkdownCommand.bold.apply(to: wrapped.text, selection: wrapped.selection)
        #expect(unwrapped.text == "make it big")

        let placeholder = MarkdownCommand.code.apply(to: "", selection: 0..<0)
        #expect(placeholder.text == "`code`")
        #expect(placeholder.selection == 1..<5)
    }

    @Test func listCommandsPrefixEveryTouchedLineAndToggleOff() {
        let listed = MarkdownCommand.bulletList.apply(to: "one\ntwo\nthree", selection: 1..<5)
        #expect(listed.text == "- one\n- two\nthree")
        let numbered = MarkdownCommand.numberedList.apply(to: "a\nb", selection: 0..<3)
        #expect(numbered.text == "1. a\n2. b")
        #expect(MarkdownCommand.bulletList.apply(to: listed.text, selection: 0..<11).text == "one\ntwo\nthree")
        #expect(MarkdownCommand.checklist.apply(to: "todo", selection: 4..<4).text == "- [ ] todo")
    }

    @Test func linkSelectsTheURLPlaceholder() {
        let result = MarkdownCommand.link.apply(to: "see docs", selection: 4..<8)
        #expect(result.text == "see [docs](https://)")
        let start = String.Index(utf16Offset: result.selection.lowerBound, in: result.text)
        let end = String.Index(utf16Offset: result.selection.upperBound, in: result.text)
        #expect(result.text[start..<end] == "https://")
    }

    @Test func attachmentsEmbedAsImageOrLink() {
        let image = Attachment(id: "a1", filename: "shot.png", url: "u", contentType: "image/png")
        let file = Attachment(id: "a2", filename: "log [1].txt", url: "u", contentType: "text/plain")
        #expect(image.markdownEmbed == "![shot.png](/api/attachments/a1/download)")
        #expect(file.markdownEmbed == "[log (1).txt](/api/attachments/a2/download)")
    }
}
