import Foundation
import Observation

/// A doc's versions, one version's content at a time, and restore.
@MainActor
@Observable
public final class DocHistoryStore {
    public private(set) var versions: LoadState<[DocVersion]> = .idle
    /// Versions already fetched with their content, by number.
    public private(set) var loaded: [Int: DocVersion] = [:]
    public private(set) var isRestoring = false
    public private(set) var mutationError: String?

    public let docID: String
    private let api: APIClient

    public init(api: APIClient, docID: String) {
        self.api = api
        self.docID = docID
    }

    public func refresh() async {
        if versions.value == nil { versions = .loading }
        do {
            versions = .loaded(try await api.docVersions(id: docID))
        } catch is CancellationError {
        } catch {
            if versions.value == nil { versions = .failed(error.userMessage) }
        }
    }

    /// Fetches a version's content once; later calls use the cache.
    public func load(_ number: Int) async -> DocVersion? {
        if let cached = loaded[number], cached.content != nil { return cached }
        do {
            let version = try await api.docVersion(id: docID, number: number)
            loaded[number] = version
            return version
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    /// Restore is offered for every version except the current one.
    public func canRestore(_ number: Int, current doc: Doc?) -> Bool {
        guard let doc, !isRestoring else { return false }
        return number != doc.summary.versionCount
    }

    /// Makes `number` current again, as a new version on top of `doc`.
    public func restore(_ number: Int, on doc: Doc) async -> Doc? {
        isRestoring = true
        defer { isRestoring = false }
        do {
            let restored = try await api.restoreDoc(id: docID, baseRevision: doc.revision, version: number)
            await refresh()
            return restored
        } catch is DocRevisionConflict {
            mutationError = localized("Someone saved this doc a moment ago. Check the latest version and try again.")
            return nil
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    public func clearError() { mutationError = nil }
}
