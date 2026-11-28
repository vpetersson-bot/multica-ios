import Foundation

/// The settings pages and who sees them, following the web settings sidebar
/// (`packages/views/settings/components/settings-page.tsx`).
public enum SettingsPage: String, CaseIterable, Hashable, Sendable, Identifiable {
    // Personal
    case profile, preferences, appearance, notifications, shortcuts, voiceInput, tokens
    // Workspace
    case general, members, billing
    // Issues
    case workflows, labels, properties, quickActions
    // Connections
    case code, channels, mcp, plugins

    public var id: String { rawValue }

    public enum Group: String, CaseIterable, Sendable {
        case personal, workspace, issues, connections
    }

    public var group: Group {
        switch self {
        case .profile, .preferences, .appearance, .notifications, .shortcuts, .voiceInput, .tokens: .personal
        case .general, .members, .billing: .workspace
        case .workflows, .labels, .properties, .quickActions: .issues
        case .code, .channels, .mcp, .plugins: .connections
        }
    }

    /// Owners and admins manage it; members get a read-only page with a lock in the list.
    public var isAdminOnly: Bool {
        switch self {
        case .general, .members, .properties, .code, .mcp, .plugins: true
        default: false
        }
    }

    /// The pages a member with `role` sees, in sidebar order. Guests have personal settings only.
    public static func visible(for role: MemberRole?) -> [SettingsPage] {
        allCases.filter { page in
            role != .guest || page.group == .personal
        }
    }

    /// Whether `role` can change what the page shows.
    public static func canEdit(_ page: SettingsPage, role: MemberRole?) -> Bool {
        guard let role, role != .guest || page.group == .personal else { return false }
        return !page.isAdminOnly || role.canAdminister
    }
}
