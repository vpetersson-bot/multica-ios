import Foundation
import Observation

/// A doc's discussions: list, start one on a quote, reply, resolve and
/// reopen, delete. Resolving and deleting show at once and roll back if the
/// server refuses; `doc_comment:changed` refetches, as the web does.
@MainActor
@Observable
public final class DocCommentsStore {
    public private(set) var comments: LoadState<[DocComment]> = .idle
    public private(set) var isSending = false
    /// Discussions with a resolve, reopen or delete in flight.
    public private(set) var busy: Set<String> = []
    public private(set) var mutationError: String?

    public let docID: String
    private let api: APIClient
    private let userID: String
    private let now: @Sendable () -> Date
    /// A change arrived while one of ours was in flight; refetch once it settles.
    private var changedMeanwhile = false

    public init(api: APIClient, docID: String, userID: String, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.docID = docID
        self.userID = userID
        self.now = now
    }

    public var threads: [DocThread] { DocThread.group(comments.value ?? []) }
    public var openThreads: [DocThread] { threads.filter { !$0.isResolved } }
    public var resolvedThreads: [DocThread] { threads.filter(\.isResolved) }

    public func thread(_ id: String) -> DocThread? { threads.first { $0.id == id } }

    /// Discussions whose quote is no longer in the doc's text.
    public func missingThreadIDs(in text: DocRenderedText) -> Set<String> {
        Set(threads.filter { $0.root.anchor.locate(in: text.text) == nil }.map(\.id))
    }

    /// Only the author deletes a comment (the server checks too).
    public func canDelete(_ comment: DocComment) -> Bool {
        comment.authorType == .member && comment.authorID == userID
    }

    public func refresh() async {
        if comments.value == nil { comments = .loading }
        do {
            comments = .loaded(try await api.docComments(docID: docID))
        } catch is CancellationError {
        } catch {
            if comments.value == nil { comments = .failed(error.userMessage) }
        }
    }

    /// Starts a discussion on `anchor`. Returns the new discussion's id.
    @discardableResult
    public func startDiscussion(on anchor: DocAnchor, content: String) async -> String? {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !anchor.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var trimmed = anchor
        if trimmed.quote.count > DocAnchor.maxQuoteLength { trimmed.quote = String(trimmed.quote.prefix(DocAnchor.maxQuoteLength)) }
        return await send { try await self.api.createDocDiscussion(docID: self.docID, content: text, anchor: trimmed) }
    }

    @discardableResult
    public func reply(to threadID: String, content: String) async -> String? {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return await send { try await self.api.replyToDocComment(docID: self.docID, parentID: threadID, content: text) }
    }

    private func send(_ request: @escaping @MainActor () async throws -> DocComment) async -> String? {
        isSending = true
        var created: String?
        do {
            let comment = try await request()
            var list = comments.value ?? []
            list.removeAll { $0.id == comment.id }
            list.append(comment)
            comments = .loaded(list)
            created = comment.id
        } catch {
            mutationError = error.userMessage
        }
        isSending = false
        await settle()
        return created
    }

    private func settle() async {
        guard changedMeanwhile, busy.isEmpty, !isSending else { return }
        changedMeanwhile = false
        await refresh()
    }

    public func setResolved(_ threadID: String, _ resolved: Bool) async {
        guard let root = thread(threadID)?.root, root.isResolved != resolved, !busy.contains(threadID) else { return }
        busy.insert(threadID)
        let before = comments.value ?? []
        var optimistic = root
        optimistic.resolvedAt = resolved ? now() : nil
        optimistic.resolvedByType = resolved ? .member : nil
        optimistic.resolvedByID = resolved ? userID : nil
        replace(optimistic)
        do {
            replace(try await api.setDocDiscussionResolved(docID: docID, commentID: threadID, resolved: resolved))
        } catch {
            comments = .loaded(before)
            mutationError = error.userMessage
        }
        busy.remove(threadID)
        await settle()
    }

    /// Deletes a comment; deleting a discussion's first comment deletes the discussion.
    public func delete(_ comment: DocComment) async {
        let key = comment.parentID ?? comment.id
        guard canDelete(comment), !busy.contains(key) else { return }
        busy.insert(key)
        let before = comments.value ?? []
        comments = .loaded(before.filter { $0.id != comment.id && (comment.parentID != nil || $0.parentID != comment.id) })
        do {
            try await api.deleteDocComment(docID: docID, commentID: comment.id)
        } catch APIError.http(status: 404, _) {
            // Already gone.
        } catch {
            comments = .loaded(before)
            mutationError = error.userMessage
        }
        busy.remove(key)
        await settle()
    }

    private func replace(_ comment: DocComment) {
        guard var list = comments.value, let index = list.firstIndex(where: { $0.id == comment.id }) else { return }
        list[index] = comment
        comments = .loaded(list)
    }

    public func clearError() { mutationError = nil }

    /// `doc_comment:changed` names the doc; anything on this one refetches.
    public func apply(_ event: RealtimeEvent) async {
        switch event.type {
        case "doc_comment:changed":
            guard DocsTreeStore.string(event, "doc_id") == docID else { return }
            if busy.isEmpty && !isSending {
                await refresh()
            } else {
                changedMeanwhile = true
            }
        default:
            break
        }
    }
}
