import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The single seam between `APIClient` and the network, so tests can answer
/// requests without a server.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.transport("Unexpected response type")
        }
        return (data, http)
    }
}
