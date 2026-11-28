import Foundation

/// The lifecycle of data a screen shows. Keeps the last good value while
/// refreshing so lists don't flash empty on pull-to-refresh.
public enum LoadState<Value: Sendable>: Sendable {
    case idle
    case loading
    case loaded(Value)
    case failed(String)

    public var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }

    public var errorMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }

    public var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

extension Error {
    /// A sentence fit for showing to a person.
    public var userMessage: String {
        (self as? any LocalizedError)?.errorDescription ?? localizedDescription
    }
}
