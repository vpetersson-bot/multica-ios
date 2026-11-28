import Foundation
import Observation

/// One doc: read it, edit its title and Markdown, save on top of the
/// revision it was loaded at, and notice when someone else saved first.
@MainActor
@Observable
public final class DocStore {
    public enum SaveState: Equatable, Sendable {
        case idle
        case saving
        /// Someone else saved since this draft started; the draft is kept.
        case conflict
        case failed(String)
    }

    public private(set) var doc: LoadState<Doc>
    public private(set) var isEditing = false
    public var draftTitle = ""
    public var draftContent = ""
    public private(set) var saveState: SaveState = .idle
    /// A newer revision arrived while editing; shown as a notice, not merged.
    public private(set) var hasRemoteChanges = false
    /// The blocks both sides changed, when the last save was refused for that.
    public private(set) var conflict: DocRevisionConflict?
    /// The last save was merged with changes others made meanwhile.
    public private(set) var lastSaveMerged = false
    /// Set once the doc is deleted, here or elsewhere.
    public private(set) var isDeleted = false
    public private(set) var mutationError: String?

    public let docID: String
    private let api: APIClient
    private let onChange: @MainActor (DocSummary?) -> Void
    /// The revision the draft was started from; the save's `base_revision`.
    private var baseRevision: Int?

    /// - Parameter onChange: told about every saved change (nil once deleted), so the tree stays current.
    public init(api: APIClient, docID: String, onChange: @escaping @MainActor (DocSummary?) -> Void = { _ in }) {
        self.api = api
        self.docID = docID
        self.doc = .idle
        self.onChange = onChange
    }

    public var hasUnsavedChanges: Bool {
        guard isEditing, let doc = doc.value else { return false }
        return draftTitle != doc.title || draftContent != doc.content
    }

    public func refresh() async {
        if doc.value == nil { doc = .loading }
        do {
            let loaded = try await api.doc(id: docID)
            doc = .loaded(loaded)
            if !isEditing { hasRemoteChanges = false }
        } catch is CancellationError {
        } catch APIError.http(status: 404, _) {
            isDeleted = true
        } catch {
            if doc.value == nil { doc = .failed(error.userMessage) }
        }
    }

    // MARK: Editing

    /// Starts editing from the doc as it is right now, with what people are
    /// typing in its live session saved first, so the draft's base revision
    /// is as recent as it can be. Falls back to the loaded doc offline.
    public func startEditing() async {
        if let latest = try? await api.flushedDoc(id: docID) {
            doc = .loaded(latest)
        }
        beginEditing()
    }

    public func beginEditing() {
        guard let doc = doc.value else { return }
        conflict = nil
        lastSaveMerged = false
        draftTitle = doc.title
        draftContent = doc.content
        baseRevision = doc.revision
        saveState = .idle
        hasRemoteChanges = false
        isEditing = true
    }

    public func cancelEditing() {
        isEditing = false
        saveState = .idle
        conflict = nil
        baseRevision = nil
        if hasRemoteChanges {
            hasRemoteChanges = false
            Task { await refresh() }
        }
    }

    /// Saves the draft. Unchanged drafts end editing without a request.
    @discardableResult
    public func save() async -> Bool {
        guard isEditing, let current = doc.value, let baseRevision else { return false }
        guard hasUnsavedChanges else {
            cancelEditing()
            return true
        }
        saveState = .saving
        do {
            // Only what changed: a title alone never touches the body. A body
            // based on an older revision is merged by the server with what
            // others saved or typed since, when live editing is on.
            let saved = try await api.saveDoc(
                id: docID, baseRevision: baseRevision,
                title: draftTitle != current.title ? draftTitle : nil,
                content: draftContent != current.content ? draftContent : nil)
            finish(with: saved.doc)
            lastSaveMerged = saved.merged
            return true
        } catch let refused as DocRevisionConflict {
            conflict = refused
            saveState = .conflict
            return false
        } catch {
            saveState = .failed(error.userMessage)
            return false
        }
    }

    /// After a conflict: save this draft over the newer revision.
    @discardableResult
    public func overwrite() async -> Bool {
        do {
            let latest = try await api.flushedDoc(id: docID)
            doc = .loaded(latest)
            baseRevision = latest.revision
            saveState = .saving
            let saved = try await api.updateDoc(id: docID, baseRevision: latest.revision, title: draftTitle, content: draftContent)
            finish(with: saved)
            return true
        } catch let refused as DocRevisionConflict {
            conflict = refused
            saveState = .conflict
            return false
        } catch {
            saveState = .failed(error.userMessage)
            return false
        }
    }

    /// After a conflict: drop the draft and show the newer revision.
    public func discardDraftAndReload() async {
        isEditing = false
        saveState = .idle
        conflict = nil
        baseRevision = nil
        hasRemoteChanges = false
        await refresh()
    }

    private func finish(with saved: Doc) {
        doc = .loaded(saved)
        isEditing = false
        saveState = .idle
        conflict = nil
        baseRevision = nil
        hasRemoteChanges = false
        onChange(saved.summary)
    }

    /// After a restore from history.
    public func replace(with doc: Doc) {
        self.doc = .loaded(doc)
        onChange(doc.summary)
    }

    @discardableResult
    public func delete() async -> Bool {
        do {
            try await api.deleteDoc(id: docID)
            isDeleted = true
            onChange(nil)
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    public func clearError() { mutationError = nil }

    public func dismissMergeNotice() { lastSaveMerged = false }

    // MARK: Realtime

    /// A newer save elsewhere reloads the doc, unless a draft is open:
    /// then it raises a notice and the draft is left alone.
    public func apply(_ event: RealtimeEvent) async {
        switch event.type {
        case "doc:updated":
            guard let summary = event.decodePayload(DocSummary.self, at: "doc"), summary.id == docID,
                let current = doc.value, summary.revision > current.revision
            else { return }
            if isEditing {
                hasRemoteChanges = true
            } else {
                await refresh()
            }
        case "doc:deleted":
            if DocsTreeStore.string(event, "doc_id") == docID { isDeleted = true }
        default:
            break
        }
    }
}
