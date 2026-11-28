import Foundation
import Testing

@testable import MulticaKit

/// Issue editing against a real server (see `Integration` for the setup):
/// every write the issue detail screen makes, through the same stores.
@MainActor
@Suite("Issue editing integration", .enabled(if: Integration.isConfigured), .serialized)
struct IssueEditingIntegrationTests {
    private struct LabelBody: Codable, Sendable {
        var name: String
        var color: String
    }

    private struct PropertyBody: Codable, Sendable {
        struct Config: Codable, Sendable { var options: [Option] }
        struct Option: Codable, Sendable {
            var name: String
            var color: String
        }
        var name: String
        var type: String
        var config: Config?
    }

    @Test func fieldsLabelsBlockersAndProperties() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let me = try await api.me()
        let issue = try await api.createIssue(CreateIssueRequest(title: "Edit me"))
        let blocker = try await api.createIssue(CreateIssueRequest(title: "Blocker"))
        let store = IssueDetailStore(api: api, issueID: issue.id, currentUserID: me.id)
        await store.refresh()

        await store.setTitle("Edited title")
        await store.setDescription("**Bold** text")
        #expect(store.issue.value?.title == "Edited title")
        #expect(store.issue.value?.description == "**Bold** text")
        #expect(store.mutationError == nil)

        let label: IssueLabel = try await api.post("/api/labels", body: LabelBody(name: "ios", color: "#3b82f6"))
        await store.toggleLabel(label)
        #expect(store.issue.value?.labels.map(\.id) == [label.id])
        #expect(try await api.issue(id: issue.id).labels.map(\.id) == [label.id])
        await store.toggleLabel(label)
        #expect(store.issue.value?.labels.isEmpty == true)

        let found = try await api.searchIssues("Blocker")
        #expect(found.contains { $0.id == blocker.id })
        await store.addBlocker(blocker.id)
        #expect(store.issue.value?.blockedBy.map(\.id) == [blocker.id])
        await store.removeBlocker(blocker.id)
        #expect(store.issue.value?.blockedBy.isEmpty == true)

        let select: IssueProperty = try await api.post(
            "/api/properties",
            body: PropertyBody(name: "Platform", type: "select", config: .init(options: [.init(name: "iOS", color: "#3b82f6")])))
        let text: IssueProperty = try await api.post("/api/properties", body: PropertyBody(name: "Notes", type: "text"))
        await store.refresh()
        #expect(store.propertyCatalog.map(\.id).contains(select.id))
        let option = try #require(select.options.first)
        await store.setProperty(select, to: .string(option.id))
        await store.setProperty(text, to: .string("Hello"))
        #expect(IssuePropertyValue.string(store.issue.value?.properties[select.id]) == option.id)
        #expect(IssuePropertyValue.string(try await api.issue(id: issue.id).properties[text.id]) == "Hello")
        await store.setProperty(text, to: nil)
        #expect(store.issue.value?.properties[text.id] == nil)
        #expect(store.mutationError == nil)

        await store.toggleIssueReaction("🚀")
        #expect(try await api.issue(id: issue.id).reactions.map(\.emoji) == ["🚀"])
        await store.toggleIssueReaction("🚀")
        #expect(try await api.issue(id: issue.id).reactions.isEmpty)

        await store.setSubscribed(false)
        #expect(!store.isSubscribed)
        await store.setSubscribed(true)
        #expect(store.isSubscribed)

        #expect(await store.deleteIssue())
        await #expect(throws: APIError.self) { _ = try await api.issue(id: issue.id) }
    }

    @Test func commentsReactionsResolveAndAttachments() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let me = try await api.me()
        let issue = try await api.createIssue(CreateIssueRequest(title: "Comments"))
        let store = IssueDetailStore(api: api, issueID: issue.id, currentUserID: me.id)
        await store.refresh()

        let mention = MentionCandidate(type: .member, id: me.id, name: me.name).markdown
        #expect(await store.addComment("Hi \(mention)"))
        let root = try #require(store.rootEntries.first { $0.kind == .comment })
        #expect(Mentions.targets(in: root.content ?? "") == [ActorRef(type: .member, id: me.id)])
        #expect(await store.addComment("A reply", parentID: root.id))

        #expect(await store.editComment(root, content: "Edited"))
        #expect(store.timeline.first { $0.id == root.id }?.content == "Edited")

        await store.toggleReaction("👍", on: root)
        let reacted = try await api.timeline(issueID: issue.id).first { $0.id == root.id }
        #expect(reacted?.reactions.map(\.emoji) == ["👍"])
        await store.toggleReaction("👍", on: try #require(store.timeline.first { $0.id == root.id }))
        #expect(try await api.timeline(issueID: issue.id).first { $0.id == root.id }?.reactions.isEmpty == true)

        await store.setResolved(true, entry: root)
        #expect(store.timeline.first { $0.id == root.id }?.resolvedAt != nil)
        await store.setResolved(false, entry: root)
        #expect(store.timeline.first { $0.id == root.id }?.resolvedAt == nil)

        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        let attachment = try #require(await store.upload(png, filename: "dot.png", contentType: "image/png"))
        #expect(attachment.isImage)
        #expect(try await api.issueAttachments(issueID: issue.id).contains { $0.id == attachment.id })
        #expect(await store.addComment("Image: \(attachment.markdownEmbed)", attachmentIDs: [attachment.id]))
        #expect(try await api.attachmentData(id: attachment.id) == png)
        await store.deleteAttachment(attachment)
        #expect(store.mutationError == nil)

        // A root with replies stays as a placeholder so the reply keeps its thread.
        await store.deleteComment(try #require(store.timeline.first { $0.id == root.id }))
        let afterDelete = try await api.timeline(issueID: issue.id)
        #expect(afterDelete.first { $0.id == root.id }?.isDeleted == true)
        #expect(afterDelete.contains { $0.parentID == root.id })
        #expect(store.timeline.first { $0.id == root.id }?.isDeleted == true)
        let reply = try #require(store.timeline.first { $0.parentID == root.id })
        await store.deleteComment(reply)
        #expect(!(try await api.timeline(issueID: issue.id)).contains { $0.id == reply.id })
    }

    @Test func subIssuesStagesAndReorder() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let parent = try await api.createIssue(CreateIssueRequest(title: "Parent"))
        let store = SubIssuesStore(api: api, parentID: parent.id)
        await store.refresh()
        #expect(store.children.isEmpty)

        let first = try #require(await store.create(title: "First", stage: 1))
        let second = try #require(await store.create(title: "Second", stage: 2))
        let loose = try await api.createIssue(CreateIssueRequest(title: "Loose"))
        await store.adopt(issueID: loose.id)
        await store.refresh()
        #expect(store.children.count == 3)
        #expect(store.groups.map(\.stage) == [1, 2, nil])

        // Drag "Second" above "First": it joins stage 1.
        await store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        await store.refresh()
        #expect(store.children.first { $0.id == second.id }?.stage == 1)

        await store.setStatus(.done, for: first)
        await store.refresh()
        #expect(store.doneCount == 1)

        await store.remove(try #require(store.children.first { $0.id == loose.id }))
        await store.refresh()
        #expect(store.children.count == 2)
        #expect(store.mutationError == nil)
    }
}
