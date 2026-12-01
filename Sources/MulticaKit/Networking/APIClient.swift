import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Talks to the Multica REST API.
///
/// Mirrors the contract of the official clients: bearer auth, the current
/// workspace sent as `X-Workspace-Slug` (the server resolves it and checks
/// membership), a request ID per call, and a hard timeout so a request iOS
/// suspended in the background can't hang forever.
public actor APIClient {
    public nonisolated let server: ServerConfiguration
    let transport: any HTTPTransport
    private let clientVersion: String
    private var token: String?
    private var workspaceSlug: String?
    private var onUnauthorized: (@Sendable () async -> Void)?

    public static let requestTimeout: TimeInterval = 30

    public init(server: ServerConfiguration, transport: any HTTPTransport = URLSessionTransport(), clientVersion: String = "0.1.0") {
        self.server = server
        self.transport = transport
        self.clientVersion = clientVersion
    }

    public func setToken(_ token: String?) { self.token = token }
    public func currentToken() -> String? { token }
    public func setWorkspaceSlug(_ slug: String?) { self.workspaceSlug = slug }
    public func setUnauthorizedHandler(_ handler: (@Sendable () async -> Void)?) { self.onUnauthorized = handler }

    // MARK: - Core request plumbing

    public func get<Response: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> Response {
        try await send(method: "GET", path: path, query: query, body: Optional<EmptyBody>.none)
    }

    public func post<Response: Decodable & Sendable>(
        _ path: String, query: [URLQueryItem] = [], body: (some Encodable & Sendable)? = Optional<EmptyBody>.none
    ) async throws -> Response {
        try await send(method: "POST", path: path, query: query, body: body)
    }

    public func put<Response: Decodable & Sendable>(_ path: String, body: some Encodable & Sendable) async throws -> Response {
        try await send(method: "PUT", path: path, body: body)
    }

    public func patch<Response: Decodable & Sendable>(_ path: String, body: some Encodable & Sendable) async throws -> Response {
        try await send(method: "PATCH", path: path, body: body)
    }

    /// For writes whose response body the app does not read.
    public func perform(_ method: String, _ path: String, body: (some Encodable & Sendable)? = Optional<EmptyBody>.none) async throws {
        let _: EmptyResponse = try await send(method: method, path: path, body: body)
    }

    func makeRequest(method: String, path: String, query: [URLQueryItem], body: Data?) throws -> URLRequest {
        guard var components = URLComponents(url: server.apiURL, resolvingAgainstBaseURL: false) else {
            throw APIError.transport("Invalid server URL")
        }
        components.path = components.path.trimmingSuffix("/") + path
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.transport("Invalid request path: \(path)") }

        var request = URLRequest(url: url, timeoutInterval: Self.requestTimeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("mobile", forHTTPHeaderField: "X-Client-Platform")
        request.setValue("ios", forHTTPHeaderField: "X-Client-OS")
        request.setValue(clientVersion, forHTTPHeaderField: "X-Client-Version")
        request.setValue(UUID().uuidString.lowercased(), forHTTPHeaderField: "X-Request-ID")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let workspaceSlug { request.setValue(workspaceSlug, forHTTPHeaderField: "X-Workspace-Slug") }
        return request
    }

    private func send<Response: Decodable & Sendable, Body: Encodable & Sendable>(
        method: String, path: String, query: [URLQueryItem] = [], body: Body?
    ) async throws -> Response {
        let data = try body.map { try JSONEncoder.multica.encode($0) }
        let request = try makeRequest(method: method, path: path, query: query, body: data)
        return try await execute(request)
    }

    /// Sends a prepared request (e.g. a multipart upload) through the same
    /// error, 401 and decoding handling as every JSON call. `failure` may turn
    /// an error response into a richer error, for bodies that carry data.
    func execute<Response: Decodable & Sendable>(
        _ request: URLRequest, failure: (@Sendable (Int, Data) -> (any Error)?)? = nil
    ) async throws -> Response {
        let (responseData, response) = try await receive(request)
        guard (200..<300).contains(response.statusCode) else {
            if let error = failure?(response.statusCode, responseData) { throw error }
            throw APIError.http(status: response.statusCode, message: Self.errorMessage(from: responseData, status: response.statusCode))
        }
        return try decodeResponse(responseData, for: request)
    }

    /// Sends a request and returns any non-401 answer, error statuses included,
    /// for callers that read a structured error body.
    func receive(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let responseData: Data
        let response: HTTPURLResponse
        do {
            (responseData, response) = try await transport.send(request)
        } catch let error as APIError {
            throw error
        } catch let error as URLError where error.code == .timedOut {
            throw APIError.timedOut
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        if response.statusCode == 401 {
            // Several in-flight requests can 401 together; the handler is idempotent.
            await onUnauthorized?()
            throw APIError.unauthorized
        }
        return (responseData, response)
    }

    func decodeResponse<Response: Decodable & Sendable>(_ responseData: Data, for request: URLRequest) throws -> Response {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? ""
        if Response.self == EmptyResponse.self { return EmptyResponse() as! Response }
        if responseData.isEmpty, let empty = EmptyResponse() as? Response { return empty }
        do {
            return try JSONDecoder.multica.decode(Response.self, from: responseData)
        } catch {
            throw APIError.decoding("\(method) \(path): \(error)")
        }
    }

    static func errorMessage(from data: Data, status: Int) -> String {
        struct ServerError: Decodable {
            var message: String?
            var error: String?
        }
        if let decoded = try? JSONDecoder().decode(ServerError.self, from: data),
            let message = decoded.message ?? decoded.error, !message.isEmpty
        {
            return message
        }
        return HTTPURLResponse.localizedString(forStatusCode: status).capitalized
    }
}

public struct EmptyBody: Codable, Sendable {}
public struct EmptyResponse: Codable, Sendable {
    public init() {}
}
