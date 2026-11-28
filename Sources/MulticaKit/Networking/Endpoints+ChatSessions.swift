import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// Chat session management, the running turn, and file uploads, following
// the web chat client.

extension APIClient {
    private struct TitleBody: Codable, Sendable { var title: String }
    private struct PinnedBody: Codable, Sendable { var pinned: Bool }
    private struct ArchivedBody: Codable, Sendable { var archived: Bool }

    /// Sessions filtered by status. The web client asks for `all` and splits
    /// active from archived itself.
    public func chatSessions(status: String) async throws -> [ChatSession] {
        try await get("/api/chat/sessions", query: [URLQueryItem(name: "status", value: status)])
    }

    public func renameChatSession(id: String, title: String) async throws -> ChatSession {
        try await patch("/api/chat/sessions/\(id)", body: TitleBody(title: title))
    }

    public func setChatSessionPinned(id: String, pinned: Bool) async throws -> ChatSession {
        try await patch("/api/chat/sessions/\(id)/pin", body: PinnedBody(pinned: pinned))
    }

    public func setChatSessionArchived(id: String, archived: Bool) async throws -> ChatSession {
        try await patch("/api/chat/sessions/\(id)/archive", body: ArchivedBody(archived: archived))
    }

    /// The turn the agent is working on in this session, and what is queued behind it.
    public func pendingChatTask(sessionID: String) async throws -> ChatPendingTask {
        try await get("/api/chat/sessions/\(sessionID)/pending-task")
    }

    /// Moves a queued follow-up to the front of the session's queue.
    public func prioritizeQueuedChatTask(sessionID: String, taskID: String) async throws {
        try await perform("POST", "/api/chat/sessions/\(sessionID)/queued-tasks/\(taskID)/prioritize")
    }

    /// Uploads a file as `multipart/form-data`, bound to a chat session or
    /// an issue when given. Answers with the stored attachment.
    public func uploadFile(
        _ data: Data, filename: String, contentType: String, chatSessionID: String? = nil, issueID: String? = nil
    ) async throws -> Attachment {
        var form = MultipartForm()
        form.addFile(name: "file", filename: filename, contentType: contentType, data: data)
        if let chatSessionID { form.addField(name: "chat_session_id", value: chatSessionID) }
        if let issueID { form.addField(name: "issue_id", value: issueID) }
        var request = try makeRequest(method: "POST", path: "/api/upload-file", query: [], body: form.encoded())
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        return try await execute(request)
    }
}

/// A minimal `multipart/form-data` body.
struct MultipartForm {
    let boundary = "multica-\(UUID().uuidString.lowercased())"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(name: String, value: String) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }

    mutating func addFile(name: String, filename: String, contentType: String, data: Data) {
        let safeName = filename.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        body.append(
            Data(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(safeName)\"\r\nContent-Type: \(contentType)\r\n\r\n"
                    .utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }

    func encoded() -> Data {
        body + Data("--\(boundary)--\r\n".utf8)
    }
}
