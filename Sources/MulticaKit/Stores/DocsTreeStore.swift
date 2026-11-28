import Foundation
import Observation

/// The workspace's docs and folders, shared by every folder screen in the Docs tab.
@MainActor
@Observable
public final class DocsTreeStore {
    public private(set) var state: LoadState<DocTree> = .idle
    /// The server answered 403: Docs is switched off for this workspace.
    public private(set) var isUnavailable = false
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public var tree: DocTree { state.value ?? DocTree() }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.docTree())
            isUnavailable = false
        } catch is CancellationError {
        } catch APIError.http(status: 403, let message) {
            isUnavailable = true
            if state.value == nil { state = .failed(message) }
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    // MARK: Reading

    /// Folders directly inside `folderID` (nil = top level), in server order.
    public func folders(in folderID: String?) -> [DocFolder] { tree.folders.filter { $0.parentID == folderID } }

    /// Docs directly inside `folderID` (nil = top level), in server order.
    public func docs(in folderID: String?) -> [DocSummary] { tree.docs.filter { $0.folderID == folderID } }

    public func folder(id: String?) -> DocFolder? {
        guard let id else { return nil }
        return tree.folders.first { $0.id == id }
    }

    public func summary(id: String) -> DocSummary? { tree.docs.first { $0.id == id } }

    /// Folders from the top level down to `folderID`, inclusive.
    public func ancestry(of folderID: String?) -> [DocFolder] {
        Self.ancestry(of: folderID, in: tree.folders)
    }

    static func ancestry(of folderID: String?, in folders: [DocFolder]) -> [DocFolder] {
        let byID = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var chain: [DocFolder] = []
        var current = folderID.flatMap { byID[$0] }
        while let folder = current, chain.count <= folders.count {
            chain.insert(folder, at: 0)
            current = folder.parentID.flatMap { byID[$0] }
        }
        return chain
    }

    /// Whether `folderID` may move under `parentID` without becoming its own ancestor.
    public func canMove(folder folderID: String, to parentID: String?) -> Bool {
        guard let parentID else { return true }
        return !ancestry(of: parentID).contains { $0.id == folderID }
    }

    public struct OutlineEntry: Identifiable, Sendable {
        public let folder: DocFolder
        public let depth: Int
        public var id: String { folder.id }
    }

    /// Every folder with its depth, depth-first, for a move picker. The
    /// excluded folder and everything inside it are left out.
    public func outline(excluding excludedID: String? = nil) -> [OutlineEntry] {
        var result: [OutlineEntry] = []
        func walk(_ parent: String?, _ depth: Int) {
            for folder in folders(in: parent) where folder.id != excludedID {
                result.append(OutlineEntry(folder: folder, depth: depth))
                walk(folder.id, depth + 1)
            }
        }
        walk(nil, 0)
        return result
    }

    public func search(_ query: String) async -> [DocSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return (try? await api.searchDocs(trimmed)) ?? []
    }

    // MARK: Writes

    public func createDoc(title: String, in folderID: String?) async -> Doc? {
        do {
            let doc = try await api.createDoc(title: title, folderID: folderID)
            mutate { $0.docs.append(doc.summary) }
            return doc
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    @discardableResult
    public func createFolder(title: String, in parentID: String?) async -> DocFolder? {
        do {
            let folder = try await api.createDocFolder(title: title, parentID: parentID)
            mutate { $0.folders.append(folder) }
            return folder
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    public func renameFolder(_ folder: DocFolder, to title: String) async {
        do {
            let updated = try await api.renameDocFolder(id: folder.id, title: title)
            replace(folder: updated)
        } catch {
            mutationError = error.userMessage
        }
    }

    public func move(doc: DocSummary, to folderID: String?) async {
        guard doc.folderID != folderID else { return }
        do {
            replace(doc: try await api.moveDoc(id: doc.id, toFolder: folderID))
        } catch {
            mutationError = error.userMessage
        }
    }

    public func move(folder: DocFolder, to parentID: String?) async {
        guard folder.parentID != parentID else { return }
        guard canMove(folder: folder.id, to: parentID) else {
            mutationError = localized("A folder can't move into itself.")
            return
        }
        do {
            replace(folder: try await api.moveDocFolder(id: folder.id, toParent: parentID))
        } catch {
            mutationError = error.userMessage
        }
    }

    @discardableResult
    public func delete(doc: DocSummary) async -> Bool {
        do {
            try await api.deleteDoc(id: doc.id)
            mutate { $0.docs.removeAll { $0.id == doc.id } }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Only empty folders can be deleted; the server says so otherwise.
    @discardableResult
    public func delete(folder: DocFolder) async -> Bool {
        do {
            try await api.deleteDocFolder(id: folder.id)
            mutate { $0.folders.removeAll { $0.id == folder.id } }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Keeps the tree in step after the doc page saves.
    public func docChanged(_ summary: DocSummary) { replace(doc: summary) }

    public func docDeleted(id: String) { mutate { $0.docs.removeAll { $0.id == id } } }

    public func clearError() { mutationError = nil }

    // MARK: Realtime

    /// Doc and folder events patch the tree in place (every live save sends
    /// a `doc:updated`); one the app can't read refetches the tree.
    public func apply(_ event: RealtimeEvent) async {
        guard event.domain == "doc" || event.domain == "doc_folder" else { return }
        switch event.type {
        case "doc:created", "doc:updated":
            guard let summary = event.decodePayload(DocSummary.self, at: "doc") else { return await refresh() }
            if let known = self.summary(id: summary.id), summary.revision < known.revision { return }
            replace(doc: summary)
        case "doc:deleted":
            guard let id = Self.string(event, "doc_id") else { return await refresh() }
            docDeleted(id: id)
        case "doc_folder:created", "doc_folder:updated":
            guard let folder = event.decodePayload(DocFolder.self, at: "folder") else { return await refresh() }
            replace(folder: folder)
        case "doc_folder:deleted":
            guard let id = Self.string(event, "folder_id") else { return await refresh() }
            mutate { $0.folders.removeAll { $0.id == id } }
        default:
            break
        }
    }

    static func string(_ event: RealtimeEvent, _ key: String) -> String? {
        guard case .object(let payload)? = event.payload else { return nil }
        return payload[key]?.stringValue
    }

    // MARK: Helpers

    private func mutate(_ transform: (inout DocTree) -> Void) {
        var tree = self.tree
        transform(&tree)
        state = .loaded(tree)
    }

    private func replace(doc: DocSummary) {
        mutate { tree in
            if let index = tree.docs.firstIndex(where: { $0.id == doc.id }) {
                tree.docs[index] = doc
            } else {
                tree.docs.append(doc)
            }
        }
    }

    private func replace(folder: DocFolder) {
        mutate { tree in
            if let index = tree.folders.firstIndex(where: { $0.id == folder.id }) {
                tree.folders[index] = folder
            } else {
                tree.folders.append(folder)
            }
        }
    }
}
