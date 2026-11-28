import Foundation

/// Where the app talks to. Multica Cloud by default; self-hosted servers set
/// their own API origin.
public struct ServerConfiguration: Codable, Hashable, Sendable {
    public var apiURL: URL

    public init(apiURL: URL) {
        self.apiURL = apiURL
    }

    public static let cloud = ServerConfiguration(apiURL: URL(string: "https://api.multica.ai")!)

    /// `http(s)://host` → `ws(s)://host/ws`, matching the web and mobile clients.
    public var webSocketURL: URL {
        var components = URLComponents(url: apiURL, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        components.path = components.path.trimmingSuffix("/") + "/ws"
        return components.url!
    }

    /// Parses what a person typed into the server field: tolerates a missing
    /// scheme and trailing slashes, and rejects anything without a host.
    public static func parse(_ input: String) -> ServerConfiguration? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard var components = URLComponents(string: text),
            let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let host = components.host, !host.isEmpty
        else { return nil }
        components.path = components.path.trimmingSuffix("/")
        components.query = nil
        components.fragment = nil
        return components.url.map(ServerConfiguration.init(apiURL:))
    }
}

extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        var result = self
        while result.hasSuffix(suffix) { result.removeLast(suffix.count) }
        return result
    }
}
