import Foundation

/// Signing in through the web app, which is how Google sign-in works.
///
/// The server's Google client is a web client, so Google only redirects to
/// the web app. The desktop app's flow is reused: open
/// `<web>/login?platform=desktop`, sign in there (Google, or an email code),
/// and the web app hands back `multica://auth/callback?token=<jwt>`, which
/// `ASWebAuthenticationSession` captures (apps/web/app/auth/callback).
public enum WebSignIn {
    public static let callbackScheme = DeepLink.scheme

    /// The page to open in the authentication session.
    public static func loginURL(on server: ServerConfiguration) -> URL {
        var components = URLComponents(url: server.webURL, resolvingAgainstBaseURL: false)!
        components.path = components.path.trimmingSuffix("/") + "/login"
        components.queryItems = [URLQueryItem(name: "platform", value: "desktop")]
        return components.url!
    }

    public enum CallbackError: Error, LocalizedError, Sendable, Equatable {
        case missingToken
        case server(String)

        public var errorDescription: String? {
            switch self {
            case .missingToken: localized("Sign-in didn't return a session. Try again.")
            case .server(let message): message
            }
        }
    }

    /// Reads the session token from the callback URL.
    public static func token(from callback: URL) throws -> String {
        let components = URLComponents(url: callback, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value, !error.isEmpty {
            throw CallbackError.server(error)
        }
        guard callback.scheme?.lowercased() == callbackScheme,
            let token = items.first(where: { $0.name == "token" })?.value, !token.isEmpty
        else { throw CallbackError.missingToken }
        return token
    }
}
