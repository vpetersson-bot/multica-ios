import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        try JSONDecoder.multica.decode(T.self, from: data(name))
    }
}

/// Answers requests from a routing table and records what was sent.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    struct Route {
        var status: Int
        var body: Data
    }

    private let lock = NSLock()
    private var routes: [String: Route] = [:]
    private(set) var requests: [URLRequest] = []

    func respond(_ method: String, _ path: String, status: Int = 200, json: String) {
        lock.withLock { routes["\(method) \(path)"] = Route(status: status, body: Data(json.utf8)) }
    }

    func respond(_ method: String, _ path: String, status: Int = 200, fixture: String) throws {
        let data = try Fixture.data(fixture)
        lock.withLock { routes["\(method) \(path)"] = Route(status: status, body: data) }
    }

    var sentRequests: [URLRequest] { lock.withLock { requests } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        let route = lock.withLock { () -> Route? in
            requests.append(request)
            return routes[key]
        }
        let resolved = route ?? Route(status: 404, body: Data(#"{"message":"no route for \#(key)"}"#.utf8))
        let response = HTTPURLResponse(url: request.url!, statusCode: resolved.status, httpVersion: nil, headerFields: nil)!
        return (resolved.body, response)
    }
}

extension URLRequest {
    var jsonBody: [String: JSONValue]? {
        guard let httpBody else { return nil }
        return try? JSONDecoder().decode([String: JSONValue].self, from: httpBody)
    }
}
