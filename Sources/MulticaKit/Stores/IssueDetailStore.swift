import Foundation
import Observation

/// Everything on the issue detail screen except sub-issues: the issue and its
/// fields, labels, blockers, custom properties, reactions, subscribers,
/// attachments and the comment timeline. Every write goes to the server and
/// the screen adopts the server's answer; reactions and labels update
/// optimistically and roll back if the server refuses.
@MainActor
@Observable
public final class IssueDetailStore {
    public let issueID: String
    public private(set) var issue: LoadState<Issue> = .idle
    public private(set) var timeline: [TimelineEntry] = []
    public private(set) var subscribers: [IssueSubscriber] = []
    public private(set) var attachments: [Attachment] = []
    /// The workspace's active custom properties, in catalog order.
    public private(set) var propertyCatalog: [IssueProperty] = []
    public private(set) var isSendingComment = false
    public private(set) var isUploading = false
    public private(set) var isDeleted = false
    public private(set) var mutationError: String?

    public let api: APIClient
    /// The signed-in user, for "my" reactions and the subscribe toggle.
    public let currentUserID: String
    /// Called with every authoritative issue the server returns, so lists can patch themselves.
    private let onIssueChanged: @MainActor (Issue) -> Void

    public init(
        api: APIClient, issueID: String, currentUserID: String = "", onIssueChanged: @escaping @MainActor (Issue) -> Void = { _ in }
    ) {
        self.api = api
        self.issueID = issueID
        self.currentUserID = currentUserID
        self.onIssueChanged = onIssueChanged
    }

    /// Top-level comments and activity, oldest first.
    public var rootEntries: [TimelineEntry] {
        timeline.filter { $0.parentID == nil }.sorted { $0.createdAt < $1.createdAt }
    }

    public func replies(to entry: TimelineEntry) -> [TimelineEntry] {
        timeline.filter { $0.parentID == entry.id }.sorted { $0.createdAt < $1.createdAt }
    }

    public var isSubscribed: Bool {
        subscribers.contains { $0.userType == .member && $0.userID == currentUserID }
    }

    // MARK: Loading

    public func refresh() async {
        if issue.value == nil { issue = .loading }
        do {
            async let issue = api.issue(id: issueID)
            async let timeline = api.timeline(issueID: issueID)
            async let subscribers = api.issueSubscribers(issueID: issueID)
            async let attachments = api.issueAttachments(issueID: issueID)
            async let catalog = api.properties()
            self.issue = .loaded(try await issue)
            self.timeline = (try? await timeline) ?? self.timeline
            self.subscribers = (try? await subscribers) ?? self.subscribers
            self.attachments = (try? await attachments) ?? self.attachments
            if let catalog = try? await catalog {
                propertyCatalog = catalog.filter { !$0.archived }.sorted { $0.position < $1.position }
            }
        } catch is CancellationError {
        } catch APIError.http(status: 404, _) {
            isDeleted = true
            issue = .failed(localized("This issue was deleted."))
        } catch {
            if issue.value == nil { issue = .failed(error.userMessage) }
        }
    }

    // MARK: Fields

    public func update(_ request: UpdateIssueRequest) async {
        mutationError = nil
        do {
            let updated = try await api.updateIssue(id: issueID, request)
            adopt(updated)
            await refreshTimeline()
        } catch {
            mutationError = error.userMessage
        }
    }

    public func setStatus(_ status: IssueStatus) async { await update(UpdateIssueRequest(status: status)) }
    public func setPriority(_ priority: IssuePriority) async { await update(UpdateIssueRequest(priority: priority)) }

    /// Renames the issue. Blank titles are refused, as on web.
    public func setTitle(_ title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != issue.value?.title else { return }
        await update(UpdateIssueRequest(title: trimmed))
    }

    /// Saves the description, binding any files uploaded while editing it.
    public func setDescription(_ description: String, attachmentIDs: [String] = []) async {
        guard description != (issue.value?.description ?? "") || !attachmentIDs.isEmpty else { return }
        var request = UpdateIssueRequest(description: description)
        request.attachmentIDs = attachmentIDs.isEmpty ? nil : attachmentIDs
        await update(request)
    }

    public func setAssignee(_ assignee: ActorRef?) async {
        var request = UpdateIssueRequest()
        request.assignee = assignee.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setProject(_ projectID: String?) async {
        var request = UpdateIssueRequest()
        request.projectID = projectID.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setDueDate(_ dueDate: String?) async {
        var request = UpdateIssueRequest()
        request.dueDate = dueDate.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setStartDate(_ startDate: String?) async {
        var request = UpdateIssueRequest()
        request.startDate = startDate.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setParent(_ parentID: String?) async {
        var request = UpdateIssueRequest()
        request.parentIssueID = parentID.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setStage(_ stage: Int?) async {
        var request = UpdateIssueRequest()
        request.stage = stage.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    // MARK: Labels

    /// Adds or removes a label, showing the change at once.
    public func toggleLabel(_ label: IssueLabel) async {
        guard var current = issue.value else { return }
        let previous = current.labels
        let attached = previous.contains { $0.id == label.id }
        current.labels = attached ? previous.filter { $0.id != label.id } : previous + [label]
        issue = .loaded(current)
        mutationError = nil
        do {
            let labels =
                attached
                ? try await api.detachLabel(issueID: issueID, labelID: label.id)
                : try await api.attachLabel(issueID: issueID, labelID: label.id)
            patchIssue { $0.labels = labels }
        } catch {
            patchIssue { $0.labels = previous }
            mutationError = error.userMessage
        }
    }

    // MARK: Blockers

    public func addBlocker(_ blockerID: String) async {
        guard blockerID != issueID, issue.value?.blockedBy.contains(where: { $0.id == blockerID }) != true else { return }
        var request = UpdateIssueRequest()
        request.blockedBy = [blockerID]
        await update(request)
    }

    public func removeBlocker(_ blockerID: String) async {
        var request = UpdateIssueRequest()
        request.removeBlockedBy = [blockerID]
        await update(request)
    }

    // MARK: Custom properties

    /// Sets a property value, or clears it with `nil` (or an empty list).
    public func setProperty(_ property: IssueProperty, to value: JSONValue?) async {
        mutationError = nil
        let isEmpty: Bool =
            switch value {
            case nil, .null?: true
            case .string(let string)?: string.isEmpty
            case .array(let items)?: items.isEmpty
            default: false
            }
        do {
            let bag =
                isEmpty
                ? try await api.unsetIssueProperty(issueID: issueID, propertyID: property.id)
                : try await api.setIssueProperty(issueID: issueID, propertyID: property.id, value: value ?? .null)
            patchIssue { $0.properties = bag }
        } catch {
            mutationError = error.userMessage
        }
    }

    // MARK: Reactions

    /// Emoji on the issue itself, grouped, with whether the current user reacted.
    public var issueReactions: [ReactionGroup] {
        ReactionGroup.group(issue.value?.reactions.map { ($0.emoji, $0.actorType, $0.actorID) } ?? [], me: currentUserID)
    }

    public func reactionGroups(for entry: TimelineEntry) -> [ReactionGroup] {
        ReactionGroup.group(entry.reactions.map { ($0.emoji, $0.actorType, $0.actorID) }, me: currentUserID)
    }

    public func toggleIssueReaction(_ emoji: String) async {
        guard var current = issue.value else { return }
        let previous = current.reactions
        let mine = previous.contains { $0.emoji == emoji && $0.actorType == .member && $0.actorID == currentUserID }
        if mine {
            current.reactions.removeAll { $0.emoji == emoji && $0.actorType == .member && $0.actorID == currentUserID }
        } else {
            current.reactions.append(
                IssueReaction(
                    id: "local-\(UUID().uuidString)", issueID: issueID, actorType: .member, actorID: currentUserID, emoji: emoji,
                    createdAt: .now))
        }
        issue = .loaded(current)
        do {
            if mine {
                try await api.removeIssueReaction(issueID: issueID, emoji: emoji)
            } else {
                try await api.addIssueReaction(issueID: issueID, emoji: emoji)
            }
        } catch {
            patchIssue { $0.reactions = previous }
            mutationError = error.userMessage
        }
    }

    public func toggleReaction(_ emoji: String, on entry: TimelineEntry) async {
        guard let index = timeline.firstIndex(where: { $0.id == entry.id }) else { return }
        let previous = timeline[index].reactions
        let mine = previous.contains { $0.emoji == emoji && $0.actorType == .member && $0.actorID == currentUserID }
        if mine {
            timeline[index].reactions.removeAll { $0.emoji == emoji && $0.actorType == .member && $0.actorID == currentUserID }
        } else {
            timeline[index].reactions.append(
                Reaction(id: "local-\(UUID().uuidString)", commentID: entry.id, actorType: .member, actorID: currentUserID, emoji: emoji))
        }
        do {
            if mine {
                try await api.removeCommentReaction(commentID: entry.id, emoji: emoji)
            } else {
                try await api.addCommentReaction(commentID: entry.id, emoji: emoji)
            }
        } catch {
            if let index = timeline.firstIndex(where: { $0.id == entry.id }) { timeline[index].reactions = previous }
            mutationError = error.userMessage
        }
    }

    // MARK: Comments

    /// Posts a comment. Returns false (and keeps the draft with the caller) on failure.
    @discardableResult
    public func addComment(
        _ content: String, parentID: String? = nil, attachmentIDs: [String] = [], steerTaskIDs: [String] = []
    ) async -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        isSendingComment = true
        defer { isSendingComment = false }
        do {
            _ = try await api.createComment(
                issueID: issueID,
                CreateCommentRequest(
                    content: trimmed, parentID: parentID, attachmentIDs: attachmentIDs.isEmpty ? nil : attachmentIDs,
                    steerTaskIDs: steerTaskIDs.isEmpty ? nil : steerTaskIDs))
            await refreshTimeline()
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Saves an edited comment. Returns false on failure so the editor stays open.
    @discardableResult
    public func editComment(_ entry: TimelineEntry, content: String, attachmentIDs: [String] = []) async -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        mutationError = nil
        do {
            let updated = try await api.updateComment(
                id: entry.id, UpdateCommentRequest(content: trimmed, attachmentIDs: attachmentIDs.isEmpty ? nil : attachmentIDs))
            if let index = timeline.firstIndex(where: { $0.id == entry.id }) {
                timeline[index].content = updated.content
                timeline[index].attachments = updated.attachments
            }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Deletes a comment. One with replies stays as an empty placeholder so
    /// its thread survives, which is what the server does too.
    public func deleteComment(_ entry: TimelineEntry) async {
        mutationError = nil
        let previous = timeline
        if timeline.contains(where: { $0.parentID == entry.id }), let index = timeline.firstIndex(where: { $0.id == entry.id }) {
            timeline[index].isDeleted = true
            timeline[index].content = ""
            timeline[index].reactions = []
            timeline[index].attachments = []
        } else {
            timeline.removeAll { $0.id == entry.id }
        }
        do {
            try await api.deleteComment(id: entry.id)
            await refreshTimeline()
        } catch {
            timeline = previous
            mutationError = error.userMessage
        }
    }

    /// Resolves or reopens a thread. Only top-level comments can be resolved.
    public func setResolved(_ resolved: Bool, entry: TimelineEntry) async {
        guard entry.parentID == nil else { return }
        mutationError = nil
        do {
            let comment = resolved ? try await api.resolveComment(id: entry.id) : try await api.unresolveComment(id: entry.id)
            if let index = timeline.firstIndex(where: { $0.id == entry.id }) { timeline[index].resolvedAt = comment.resolvedAt }
        } catch {
            mutationError = error.userMessage
        }
    }

    /// Who may edit or delete a comment, following the web: authors always;
    /// owners and admins may also edit members' comments and delete any.
    public func permissions(for entry: TimelineEntry, role: MemberRole?) -> CommentPermissions {
        let isOwn = entry.actorType == .member && entry.actorID == currentUserID
        let canModerate = role == .owner || role == .admin
        let isGuest = role == .guest
        guard !entry.isDeleted else {
            return CommentPermissions(canEdit: false, canDelete: false, canResolve: false, canReact: false)
        }
        return CommentPermissions(
            canEdit: entry.kind == .comment && (isOwn || (canModerate && entry.actorType == .member)),
            canDelete: entry.kind == .comment && (isOwn || canModerate),
            canResolve: entry.kind == .comment && entry.parentID == nil && !isGuest,
            canReact: !isGuest)
    }

    // MARK: Subscription

    public func setSubscribed(_ subscribed: Bool) async {
        mutationError = nil
        let previous = subscribers
        if subscribed {
            subscribers.append(IssueSubscriber(issueID: issueID, userType: .member, userID: currentUserID, reason: "manual"))
        } else {
            subscribers.removeAll { $0.userType == .member && $0.userID == currentUserID }
        }
        do {
            if subscribed { try await api.subscribe(issueID: issueID) } else { try await api.unsubscribe(issueID: issueID) }
            if let fresh = try? await api.issueSubscribers(issueID: issueID) { subscribers = fresh }
        } catch {
            subscribers = previous
            mutationError = error.userMessage
        }
    }

    // MARK: Attachments

    /// Uploads a file to the issue. Returns the attachment so a description
    /// or comment can embed it; `nil` on failure.
    public func upload(_ data: Data, filename: String, contentType: String) async -> Attachment? {
        isUploading = true
        defer { isUploading = false }
        mutationError = nil
        do {
            let attachment = try await api.uploadIssueFile(data, filename: filename, contentType: contentType, issueID: issueID)
            if !attachments.contains(where: { $0.id == attachment.id }) { attachments.append(attachment) }
            return attachment
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    public func deleteAttachment(_ attachment: Attachment) async {
        mutationError = nil
        let previous = attachments
        attachments.removeAll { $0.id == attachment.id }
        do {
            try await api.deleteAttachment(id: attachment.id)
        } catch {
            attachments = previous
            mutationError = error.userMessage
        }
    }

    // MARK: Deleting

    /// Deletes the issue. Returns true when the server confirmed it.
    public func deleteIssue() async -> Bool {
        mutationError = nil
        do {
            try await api.deleteIssue(id: issueID)
            isDeleted = true
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    public func clearError() { mutationError = nil }

    // MARK: Realtime

    public func apply(_ event: RealtimeEvent) async {
        let eventIssueID =
            event.payload?["issue"]?["id"]?.stringValue
            ?? event.payload?["comment"]?["issue_id"]?.stringValue
            ?? event.payload?["issue_id"]?.stringValue
        guard eventIssueID == issueID else { return }
        switch event.type {
        case "issue:deleted":
            isDeleted = true
            issue = .failed(localized("This issue was deleted."))
        case "issue:updated":
            if let updated = event.decodePayload(Issue.self, at: "issue") {
                issue = .loaded(updated)
                await refreshTimeline()
            } else {
                await refresh()
            }
        case "issue_labels:changed":
            if let labels = event.decodePayload([IssueLabel].self, at: "labels") {
                patchIssue { $0.labels = labels }
            } else {
                await refreshIssue()
            }
        case "issue_properties:changed":
            if let bag = event.decodePayload([String: JSONValue].self, at: "properties") {
                patchIssue { $0.properties = bag }
            } else {
                await refreshIssue()
            }
        case "issue_reaction:added", "issue_reaction:removed", "issue_metadata:changed":
            await refreshIssue()
        case "issue_attachments:changed":
            if let fresh = try? await api.issueAttachments(issueID: issueID) { attachments = fresh }
        case "subscriber:added", "subscriber:removed":
            if let fresh = try? await api.issueSubscribers(issueID: issueID) { subscribers = fresh }
        default:
            switch event.domain {
            case "comment", "activity", "reaction": await refreshTimeline()
            default: break
            }
        }
    }

    // MARK: Private

    private func adopt(_ updated: Issue) {
        issue = .loaded(updated)
        onIssueChanged(updated)
    }

    private func patchIssue(_ change: (inout Issue) -> Void) {
        guard var current = issue.value else { return }
        change(&current)
        adopt(current)
    }

    private func refreshIssue() async {
        if let fresh = try? await api.issue(id: issueID) { adopt(fresh) }
    }

    private func refreshTimeline() async {
        if let entries = try? await api.timeline(issueID: issueID) { timeline = entries }
    }
}

/// What the current user may do with a comment.
public struct CommentPermissions: Equatable, Sendable {
    public var canEdit: Bool
    public var canDelete: Bool
    public var canResolve: Bool
    public var canReact: Bool
}

/// One emoji with its count and whether the current user is among the reactors.
public struct ReactionGroup: Hashable, Sendable, Identifiable {
    public var emoji: String
    public var count: Int
    public var includesMe: Bool
    public var actors: [ActorRef]

    public var id: String { emoji }

    /// Groups reactions by emoji, most used first, ties in first-use order.
    static func group(_ reactions: [(emoji: String, type: ActorType, id: String)], me: String) -> [ReactionGroup] {
        var groups: [ReactionGroup] = []
        for reaction in reactions {
            let actor = ActorRef(type: reaction.type, id: reaction.id)
            let isMe = reaction.type == .member && reaction.id == me
            if let index = groups.firstIndex(where: { $0.emoji == reaction.emoji }) {
                groups[index].count += 1
                groups[index].actors.append(actor)
                groups[index].includesMe = groups[index].includesMe || isMe
            } else {
                groups.append(ReactionGroup(emoji: reaction.emoji, count: 1, includesMe: isMe, actors: [actor]))
            }
        }
        // A stable sort keeps first-use order among equal counts.
        let firstUse = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1.emoji, $0) })
        return groups.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return (firstUse[lhs.emoji] ?? 0) < (firstUse[rhs.emoji] ?? 0)
        }
    }

    /// The quick picks the web reaction picker offers.
    public static let quickEmoji = ["👍", "👌", "❤️", "✅", "🎉", "😕", "🚀", "👀"]
}
