import Foundation

extension APIClient {
    private struct CreateWorkspaceBody: Codable, Sendable {
        var name: String
        var slug: String
        var issue_prefix: String?
    }

    /// Unauthenticated server configuration. Any HTTP or decoding failure here
    /// means the address is not a (compatible) Multica server.
    public func serverInfo() async throws -> ServerInfo { try await get("/api/config") }

    public func createWorkspace(name: String, slug: String, issuePrefix: String? = nil) async throws -> Workspace {
        try await post("/api/workspaces", body: CreateWorkspaceBody(name: name, slug: slug, issue_prefix: issuePrefix))
    }
}

extension ServerConfiguration {
    /// Resolves a URL the server sent. Self-hosted servers that store uploads
    /// locally return paths like `/uploads/…`, which are relative to the server.
    public func resolve(_ string: String?) -> URL? {
        guard let string, !string.isEmpty else { return nil }
        if string.hasPrefix("/") {
            return URL(string: apiURL.absoluteString.trimmingSuffix("/") + string)
        }
        return URL(string: string)
    }

    /// True for plain-HTTP servers outside the local network, which iOS blocks
    /// unless the connection is encrypted.
    public var isInsecureRemote: Bool {
        guard apiURL.scheme == "http", let host = apiURL.host() else { return false }
        return !Self.isLocal(host)
    }

    static func isLocal(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower.hasSuffix(".local") || !lower.contains(".") { return true }
        let octets = lower.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }
}
