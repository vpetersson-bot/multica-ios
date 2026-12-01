import Foundation

/// A doc search hit: where the query matched, with an excerpt for content hits.
public struct DocSearchHit: Decodable, Hashable, Sendable, Identifiable {
    public var summary: DocSummary
    /// `title` or `content`.
    public var matchSource: String
    public var snippet: String?

    public var id: String { summary.id }

    enum CodingKeys: String, CodingKey {
        case matchSource = "match_source"
        case snippet = "matched_snippet"
    }

    public init(from decoder: any Decoder) throws {
        summary = try DocSummary(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matchSource = (try? c.decodeIfPresent(String.self, forKey: .matchSource)) ?? "content"
        snippet = try? c.decodeIfPresent(String.self, forKey: .snippet)
    }
}

/// A doc write the server refused because someone else saved first.
///
/// With live editing on, the server merges a write based on an older
/// revision into the live doc, block by block, and only refuses it when both
/// sides changed the same block (`mergeConflict`, with those blocks). Without
/// it, any newer revision refuses the write.
public struct DocRevisionConflict: Error, Sendable, Equatable {
    public enum Kind: String, Sendable {
        case revision = "revision_conflict"
        case mergeConflict = "doc_merge_conflict"
    }

    /// One block both sides changed, as Markdown.
    public struct Block: Decodable, Hashable, Sendable {
        public var current: String
        public var incoming: String

        public init(current: String, incoming: String) {
            self.current = current
            self.incoming = incoming
        }
    }

    public var kind: Kind
    public var conflicts: [Block]
    /// The revision the doc is at now, when the server said.
    public var actualRevision: Int?

    public init(kind: Kind = .revision, conflicts: [Block] = [], actualRevision: Int? = nil) {
        self.kind = kind
        self.conflicts = conflicts
        self.actualRevision = actualRevision
    }

    private struct Body: Decodable {
        var code: String?
        var conflicts: [Block]?
        var actual_revision: Int?
    }

    /// Reads a 409 body; nil for any other answer.
    static func decode(status: Int, body: Data) -> DocRevisionConflict? {
        guard status == 409 else { return nil }
        let decoded = try? JSONDecoder().decode(Body.self, from: body)
        let kind = decoded?.code.flatMap(Kind.init(rawValue:)) ?? .revision
        return DocRevisionConflict(kind: kind, conflicts: decoded?.conflicts ?? [], actualRevision: decoded?.actual_revision)
    }
}

/// A saved doc, and whether the server merged it with changes made meanwhile.
public struct DocWriteResult: Decodable, Sendable {
    public var doc: Doc
    public var merged: Bool

    public init(doc: Doc, merged: Bool = false) {
        self.doc = doc
        self.merged = merged
    }

    enum CodingKeys: String, CodingKey { case merged }

    public init(from decoder: any Decoder) throws {
        doc = try Doc(from: decoder)
        merged = (try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Bool.self, forKey: .merged)) ?? false
    }
}

extension APIClient {
    /// Encodes a nullable id as an explicit `null`, which moves to the top level.
    private struct ParentBody: Encodable, Sendable {
        var key: String
        var id: String?
        var title: String?

        struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            if let id { try c.encode(id, forKey: Key(stringValue: key)) } else { try c.encodeNil(forKey: Key(stringValue: key)) }
            if let title { try c.encode(title, forKey: Key(stringValue: "title")) }
        }
    }

    private struct CreateDocBody: Encodable, Sendable {
        var title: String
        var content: String
        var folder_id: String?
    }

    private struct UpdateDocBody: Encodable, Sendable {
        var base_revision: Int
        var title: String?
        var content: String?
        var message: String?
        var action: DocVersionAction?
        var action_ref: Int?
    }

    private struct TitleBody: Encodable, Sendable {
        var title: String
    }

    private struct VersionList: Decodable, Sendable {
        var versions: [DocVersion]?
    }

    private struct SearchResponse: Decodable, Sendable {
        var docs: [FailableHit]?

        struct FailableHit: Decodable, Sendable {
            var hit: DocSearchHit?
            init(from decoder: any Decoder) throws { hit = try? DocSearchHit(from: decoder) }
        }
    }

    public func docTree() async throws -> DocTree { try await get("/api/docs") }

    public func doc(id: String) async throws -> Doc { try await get("/api/docs/\(id)") }

    /// The doc with what people are typing in its live session saved first,
    /// the base to start an edit from.
    public func flushedDoc(id: String) async throws -> Doc {
        try await get("/api/docs/\(id)", query: [URLQueryItem(name: "flush", value: "true")])
    }

    /// Titles and Markdown content, ranked title-first. One unreadable hit is dropped, not the whole list.
    public func searchDocs(_ query: String, limit: Int = 20) async throws -> [DocSearchHit] {
        let response: SearchResponse = try await get(
            "/api/docs/search", query: [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: String(limit))])
        return (response.docs ?? []).compactMap(\.hit)
    }

    public func createDoc(title: String, content: String = "", folderID: String?) async throws -> Doc {
        try await post("/api/docs", body: CreateDocBody(title: title, content: content, folder_id: folderID))
    }

    /// Saves a new title and/or body on top of `baseRevision`.
    /// Throws `DocRevisionConflict` when the doc changed since it was loaded.
    public func updateDoc(id: String, baseRevision: Int, title: String? = nil, content: String? = nil) async throws -> Doc {
        try await writeDoc(id: id, UpdateDocBody(base_revision: baseRevision, title: title, content: content)).doc
    }

    /// Like `updateDoc`, and says whether the server merged the write with
    /// edits made since `baseRevision` (live editing on).
    public func saveDoc(id: String, baseRevision: Int, title: String? = nil, content: String? = nil) async throws -> DocWriteResult {
        try await writeDoc(id: id, UpdateDocBody(base_revision: baseRevision, title: title, content: content))
    }

    /// Makes an earlier version current again, as a new version.
    public func restoreDoc(id: String, baseRevision: Int, version: Int) async throws -> Doc {
        try await writeDoc(id: id, UpdateDocBody(base_revision: baseRevision, action: .restore, action_ref: version)).doc
    }

    private func writeDoc(id: String, _ body: UpdateDocBody) async throws -> DocWriteResult {
        let request = try makeRequest(method: "PATCH", path: "/api/docs/\(id)", query: [], body: JSONEncoder.multica.encode(body))
        return try await execute(request) { status, data in DocRevisionConflict.decode(status: status, body: data) }
    }

    /// `folderID` nil moves the doc to the top level.
    public func moveDoc(id: String, toFolder folderID: String?) async throws -> DocSummary {
        try await post("/api/docs/\(id)/move", body: ParentBody(key: "folder_id", id: folderID))
    }

    public func deleteDoc(id: String) async throws { try await perform("DELETE", "/api/docs/\(id)") }

    /// Newest first, without content.
    public func docVersions(id: String) async throws -> [DocVersion] {
        let list: VersionList = try await get("/api/docs/\(id)/versions")
        return (list.versions ?? []).sorted { $0.number > $1.number }
    }

    /// One version with its content.
    public func docVersion(id: String, number: Int) async throws -> DocVersion {
        try await get("/api/docs/\(id)/versions/\(number)")
    }

    public func createDocFolder(title: String, parentID: String?) async throws -> DocFolder {
        try await post("/api/doc-folders", body: ParentBody(key: "parent_id", id: parentID, title: title))
    }

    public func renameDocFolder(id: String, title: String) async throws -> DocFolder {
        try await patch("/api/doc-folders/\(id)", body: TitleBody(title: title))
    }

    public func moveDocFolder(id: String, toParent parentID: String?) async throws -> DocFolder {
        try await post("/api/doc-folders/\(id)/move", body: ParentBody(key: "parent_id", id: parentID))
    }

    /// The server refuses to delete a folder that still holds docs or folders.
    public func deleteDocFolder(id: String) async throws { try await perform("DELETE", "/api/doc-folders/\(id)") }
}
