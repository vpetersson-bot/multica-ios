import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// Editing an issue in place: labels, sub-issues, blockers, custom
// properties, comments, reactions, subscriptions and attachments. Paths and
// bodies follow `packages/core/api/client.ts` in multica-ai/multica.

private struct EmojiBody: Codable, Sendable { var emoji: String }
private struct LabelBody: Codable, Sendable { var label_id: String }
private struct PropertyValueBody: Codable, Sendable { var value: JSONValue }
private struct SubscriberBody: Codable, Sendable {
    var user_id: String?
    var user_type: String?
}

// MARK: - Labels, children, search

extension APIClient {
    public func attachLabel(issueID: String, labelID: String) async throws -> [IssueLabel] {
        let response: IssueLabelsResponse = try await post("/api/issues/\(issueID)/labels", body: LabelBody(label_id: labelID))
        return response.labels
    }

    public func detachLabel(issueID: String, labelID: String) async throws -> [IssueLabel] {
        let response: IssueLabelsResponse = try await sendWithoutBody("DELETE", "/api/issues/\(issueID)/labels/\(labelID)")
        return response.labels
    }

    /// Sub-issues of a parent, in creation order (the server sorts by number).
    public func childIssues(parentID: String) async throws -> [Issue] {
        let response: ChildIssueList = try await get("/api/issues/\(parentID)/children")
        return response.issues
    }

    /// Full-text issue search, as the web's issue pickers use it.
    public func searchIssues(_ query: String, limit: Int = 20, includeClosed: Bool = true) async throws -> [Issue] {
        var items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: String(limit))]
        if includeClosed { items.append(URLQueryItem(name: "include_closed", value: "true")) }
        let response: IssueSearchResponse = try await get("/api/issues/search", query: items)
        return response.issues
    }
}

// MARK: - Custom properties

extension APIClient {
    /// The workspace's property catalog. A server that predates custom
    /// properties answers 404, which reads as an empty catalog, like on web.
    public func properties() async throws -> [IssueProperty] {
        do {
            let response: IssuePropertyList = try await get(
                "/api/properties", query: [URLQueryItem(name: "include_usage", value: "false")])
            return response.properties
        } catch APIError.http(status: 404, _) {
            return []
        }
    }

    public func setIssueProperty(issueID: String, propertyID: String, value: JSONValue) async throws -> [String: JSONValue] {
        let response: IssuePropertiesResponse = try await put(
            "/api/issues/\(issueID)/properties/\(propertyID)", body: PropertyValueBody(value: value))
        return response.properties
    }

    public func unsetIssueProperty(issueID: String, propertyID: String) async throws -> [String: JSONValue] {
        let response: IssuePropertiesResponse = try await sendWithoutBody("DELETE", "/api/issues/\(issueID)/properties/\(propertyID)")
        return response.properties
    }
}

// MARK: - Comments and reactions

extension APIClient {
    public func updateComment(id: String, _ body: UpdateCommentRequest) async throws -> Comment {
        try await put("/api/comments/\(id)", body: body)
    }

    public func resolveComment(id: String) async throws -> Comment { try await post("/api/comments/\(id)/resolve") }

    public func unresolveComment(id: String) async throws -> Comment {
        try await sendWithoutBody("DELETE", "/api/comments/\(id)/resolve")
    }

    public func addCommentReaction(commentID: String, emoji: String) async throws {
        try await perform("POST", "/api/comments/\(commentID)/reactions", body: EmojiBody(emoji: emoji))
    }

    public func removeCommentReaction(commentID: String, emoji: String) async throws {
        try await perform("DELETE", "/api/comments/\(commentID)/reactions", body: EmojiBody(emoji: emoji))
    }

    public func addIssueReaction(issueID: String, emoji: String) async throws {
        try await perform("POST", "/api/issues/\(issueID)/reactions", body: EmojiBody(emoji: emoji))
    }

    public func removeIssueReaction(issueID: String, emoji: String) async throws {
        try await perform("DELETE", "/api/issues/\(issueID)/reactions", body: EmojiBody(emoji: emoji))
    }
}

// MARK: - Subscribers

extension APIClient {
    public func issueSubscribers(issueID: String) async throws -> [IssueSubscriber] {
        try await get("/api/issues/\(issueID)/subscribers")
    }

    /// Subscribes the caller, or `user` when given.
    public func subscribe(issueID: String, user: ActorRef? = nil) async throws {
        try await perform(
            "POST", "/api/issues/\(issueID)/subscribe", body: SubscriberBody(user_id: user?.id, user_type: user?.type.rawValue))
    }

    public func unsubscribe(issueID: String, user: ActorRef? = nil) async throws {
        try await perform(
            "POST", "/api/issues/\(issueID)/unsubscribe", body: SubscriberBody(user_id: user?.id, user_type: user?.type.rawValue))
    }
}

// MARK: - Attachments

extension APIClient {
    public func issueAttachments(issueID: String) async throws -> [Attachment] {
        try await get("/api/issues/\(issueID)/attachments")
    }

    public func deleteAttachment(id: String) async throws { try await perform("DELETE", "/api/attachments/\(id)") }

    /// Uploads a file bound to an issue (and a comment, when given), as the
    /// web composer and description editor do.
    public func uploadIssueFile(
        _ data: Data, filename: String, contentType: String, issueID: String, commentID: String? = nil
    ) async throws -> Attachment {
        var form = IssueUploadForm()
        form.addFile(filename: filename, contentType: contentType, data: data)
        form.addField(name: "issue_id", value: issueID)
        if let commentID { form.addField(name: "comment_id", value: commentID) }
        var request = try makeRequest(method: "POST", path: "/api/upload-file", query: [], body: form.encoded())
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        return try await execute(request)
    }

    /// The bytes of an attachment, through the authenticated download route
    /// (which may redirect to a signed storage URL).
    public func attachmentData(id: String) async throws -> Data {
        var request = try makeRequest(method: "GET", path: "/api/attachments/\(id)/download", query: [], body: nil)
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw APIError.http(status: response.statusCode, message: Self.errorMessage(from: data, status: response.statusCode))
        }
        return data
    }
}

// MARK: - Helpers

extension APIClient {
    /// A JSON call for verbs without a dedicated helper (DELETE that answers with a body).
    fileprivate func sendWithoutBody<Response: Decodable & Sendable>(_ method: String, _ path: String) async throws -> Response {
        let request = try makeRequest(method: method, path: path, query: [], body: nil)
        return try await execute(request)
    }
}

/// A minimal `multipart/form-data` body for issue uploads.
struct IssueUploadForm {
    let boundary = "multica-\(UUID().uuidString.lowercased())"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(name: String, value: String) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }

    mutating func addFile(filename: String, contentType: String, data: Data) {
        let safeName = filename.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\r\n", with: " ")
        body.append(
            Data(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\nContent-Type: \(contentType)\r\n\r\n"
                    .utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }

    func encoded() -> Data { body + Data("--\(boundary)--\r\n".utf8) }
}
