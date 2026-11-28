import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A binary-frame WebSocket, abstracted so tests can play the server.
public protocol CollabSocket: Sendable {
    func send(_ bytes: [UInt8]) async throws
    func receive() async throws -> [UInt8]
    func close()
}

public protocol CollabSocketConnector: Sendable {
    func connect(to url: URL) -> any CollabSocket
}

public struct URLSessionCollabConnector: CollabSocketConnector {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func connect(to url: URL) -> any CollabSocket {
        let task = session.webSocketTask(with: url)
        // Saved Yjs states can be large; the service accepts up to 2 MB of Markdown.
        task.maximumMessageSize = 16 << 20
        task.resume()
        return URLSessionCollabSocket(task: task)
    }
}

final class URLSessionCollabSocket: CollabSocket, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ bytes: [UInt8]) async throws { try await task.send(.data(Data(bytes))) }

    func receive() async throws -> [UInt8] {
        switch try await task.receive() {
        case .data(let data): return [UInt8](data)
        case .string(let text): return Array(text.utf8)
        @unknown default: return []
        }
    }

    func close() { task.cancel(with: .normalClosure, reason: nil) }
}
