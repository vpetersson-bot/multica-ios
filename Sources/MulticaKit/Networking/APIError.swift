import Foundation

public enum APIError: Error, Sendable, Equatable, LocalizedError {
    /// The server answered with a non-2xx status. `message` is the server's
    /// own `message` field when it sent one.
    case http(status: Int, message: String)
    /// The session is no longer valid; the app must sign in again.
    case unauthorized
    case timedOut
    case transport(String)
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .http(_, let message): message
        case .unauthorized: localized("Your session has expired. Please sign in again.")
        case .timedOut: localized("The request timed out. Check your connection and try again.")
        case .transport(let message): message
        case .decoding: localized("The server sent a response this version of the app doesn't understand.")
        }
    }

    public var status: Int? {
        switch self {
        case .http(let status, _): status
        case .unauthorized: 401
        default: nil
        }
    }
}
