import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension APIClient {
    /// Fetches an image's bytes. Attachments and server paths are sent with the
    /// session's credentials, like every other API call; other hosts get a
    /// plain request so the token never leaves the server.
    public func imageData(_ source: ImageSource) async throws -> Data {
        let request: URLRequest
        switch source {
        case .attachment(let id):
            return try await attachmentData(id: id)
        case .serverPath(let full):
            let pieces = full.split(separator: "?", maxSplits: 1).map(String.init)
            let query = pieces.count > 1 ? URLComponents(string: "?" + pieces[1])?.queryItems ?? [] : []
            var serverRequest = try makeRequest(method: "GET", path: pieces.first ?? full, query: query, body: nil)
            serverRequest.setValue("image/*, */*", forHTTPHeaderField: "Accept")
            serverRequest.setValue(nil, forHTTPHeaderField: "Content-Type")
            request = serverRequest
        case .remote(let url):
            var remote = URLRequest(url: url, timeoutInterval: Self.requestTimeout)
            remote.setValue("image/*, */*", forHTTPHeaderField: "Accept")
            request = remote
        }
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw APIError.http(status: response.statusCode, message: Self.errorMessage(from: data, status: response.statusCode))
        }
        return data
    }
}
