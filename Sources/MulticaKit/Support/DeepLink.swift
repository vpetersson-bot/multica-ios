import Foundation

/// A place in the app that a link, notification, widget or shortcut opens.
///
/// Understands the web app's URLs (packages/core/paths/paths.ts), e.g.
/// `https://multica.ai/acme/issues/ACME-12`, and the `multica://` scheme the
/// desktop app registers, e.g. `multica://invite/<id>` or
/// `multica://open/issue?url=<web URL>`.
public enum DeepLink: Hashable, Sendable {
    /// An issue by identifier (`ACME-12`) or UUID; the server accepts either.
    case issue(workspaceSlug: String?, issue: String)
    case project(workspaceSlug: String?, projectID: String)
    case inbox(workspaceSlug: String?)
    case myIssues(workspaceSlug: String?)
    case newIssue(title: String?)
    /// An email invitation (`/invite/<id>`).
    case invitation(id: String)
    /// A workspace invite link (`/join?code=…`).
    case joinLink(code: String)

    public static let scheme = "multica"

    /// The workspace the link belongs to, when it names one.
    public var workspaceSlug: String? {
        switch self {
        case .issue(let slug, _), .project(let slug, _), .inbox(let slug), .myIssues(let slug): slug
        case .newIssue, .invitation, .joinLink: nil
        }
    }

    /// Invitations and invite links, which work before any workspace is open.
    public var isJoin: Bool {
        switch self {
        case .invitation, .joinLink: true
        default: false
        }
    }

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func query(_ name: String) -> String? {
            components?.queryItems?.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        switch scheme {
        case "http", "https":
            self.init(webPath: url.pathComponents.filter { $0 != "/" }, query: query)
        case Self.scheme:
            // multica://issue/ACME-1 → host "issue", path "/ACME-1".
            var parts = url.pathComponents.filter { $0 != "/" }
            if let host = url.host(), !host.isEmpty { parts.insert(host, at: 0) }
            self.init(appPath: parts, query: query)
        default:
            return nil
        }
    }

    private init?(webPath parts: [String], query: (String) -> String?) {
        switch parts.count {
        case 1 where parts[0] == "join":
            guard let code = query("code") else { return nil }
            self = .joinLink(code: code)
        case 2 where parts[0] == "invite":
            self = .invitation(id: parts[1])
        case 2:
            switch parts[1] {
            case "inbox": self = .inbox(workspaceSlug: parts[0])
            case "my-issues": self = .myIssues(workspaceSlug: parts[0])
            default: return nil
            }
        case 3...:
            switch parts[1] {
            case "issues": self = .issue(workspaceSlug: parts[0], issue: parts[2])
            case "projects": self = .project(workspaceSlug: parts[0], projectID: parts[2])
            default: return nil
            }
        default:
            return nil
        }
    }

    private init?(appPath parts: [String], query: (String) -> String?) {
        guard let first = parts.first else { return nil }
        let workspace = query("workspace")
        switch first {
        case "open":
            // The desktop app's form: multica://open/issue?url=<web URL>.
            guard let web = query("url").flatMap(URL.init(string:)), let link = DeepLink(url: web), web.scheme != Self.scheme
            else { return nil }
            self = link
        case "issue" where parts.count >= 2: self = .issue(workspaceSlug: workspace, issue: parts[1])
        case "project" where parts.count >= 2: self = .project(workspaceSlug: workspace, projectID: parts[1])
        case "inbox": self = .inbox(workspaceSlug: workspace)
        case "my-issues": self = .myIssues(workspaceSlug: workspace)
        case "new-issue": self = .newIssue(title: query("title"))
        case "invite" where parts.count >= 2: self = .invitation(id: parts[1])
        case "join":
            guard let code = query("code") ?? parts.dropFirst().first else { return nil }
            self = .joinLink(code: code)
        default:
            // multica://<slug>/issues/<id>: the web path under the app scheme.
            guard let link = DeepLink(webPath: parts, query: query) else { return nil }
            self = link
        }
    }

    /// The `multica://` URL for this place, for widgets and notifications.
    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        var items: [URLQueryItem] = []
        switch self {
        case .issue(let slug, let issue):
            components.host = "issue"
            components.path = "/" + issue
            if let slug { items.append(URLQueryItem(name: "workspace", value: slug)) }
        case .project(let slug, let id):
            components.host = "project"
            components.path = "/" + id
            if let slug { items.append(URLQueryItem(name: "workspace", value: slug)) }
        case .inbox(let slug):
            components.host = "inbox"
            if let slug { items.append(URLQueryItem(name: "workspace", value: slug)) }
        case .myIssues(let slug):
            components.host = "my-issues"
            if let slug { items.append(URLQueryItem(name: "workspace", value: slug)) }
        case .newIssue(let title):
            components.host = "new-issue"
            if let title, !title.isEmpty { items.append(URLQueryItem(name: "title", value: title)) }
        case .invitation(let id):
            components.host = "invite"
            components.path = "/" + id
        case .joinLink(let code):
            components.host = "join"
            items.append(URLQueryItem(name: "code", value: code))
        }
        components.queryItems = items.isEmpty ? nil : items
        return components.url!
    }

    /// The web app's address for this place on `server`, for sharing.
    public func webURL(on server: ServerConfiguration) -> URL? {
        let base = server.webURL.absoluteString.trimmingSuffix("/")
        let path: String? =
            switch self {
            case .issue(let slug?, let issue): "/\(slug)/issues/\(issue)"
            case .project(let slug?, let id): "/\(slug)/projects/\(id)"
            case .inbox(let slug?): "/\(slug)/inbox"
            case .myIssues(let slug?): "/\(slug)/my-issues"
            case .invitation(let id): "/invite/\(id)"
            case .joinLink(let code): "/join?code=\(code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code)"
            default: nil
            }
        return path.flatMap { URL(string: base + $0) }
    }
}
