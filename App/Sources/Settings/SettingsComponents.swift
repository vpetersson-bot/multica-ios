import MulticaKit
import SwiftUI

extension SettingsPage {
    var title: LocalizedStringKey {
        switch self {
        case .profile: "Profile"
        case .preferences: "Preferences"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        case .shortcuts: "Keyboard Shortcuts"
        case .voiceInput: "Voice Input"
        case .tokens: "API Tokens"
        case .general: "General"
        case .members: "Members"
        case .billing: "Billing"
        case .workflows: "Workflows"
        case .labels: "Labels"
        case .properties: "Properties"
        case .quickActions: "Quick Actions"
        case .code: "Code"
        case .channels: "Channels"
        case .mcp: "MCP Servers"
        case .plugins: "Plugins"
        }
    }

    var systemImage: String {
        switch self {
        case .profile: "person.crop.circle"
        case .preferences: "slider.horizontal.3"
        case .appearance: "paintpalette"
        case .notifications: "bell.badge"
        case .shortcuts: "keyboard"
        case .voiceInput: "mic"
        case .tokens: "key"
        case .general: "gearshape"
        case .members: "person.2"
        case .billing: "creditcard"
        case .workflows: "arrow.triangle.branch"
        case .labels: "tag"
        case .properties: "list.bullet.rectangle"
        case .quickActions: "bolt"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .channels: "bubble.left.and.bubble.right"
        case .mcp: "server.rack"
        case .plugins: "puzzlepiece.extension"
        }
    }

    /// The web settings tab, for pages that hand a step over to the browser.
    var webTab: String {
        switch self {
        case .general: "workspace"
        case .quickActions: "quick-actions"
        case .voiceInput: "voice-input"
        default: rawValue
        }
    }
}

extension SettingsPage.Group {
    var title: LocalizedStringKey {
        switch self {
        case .personal: "Personal"
        case .workspace: "Workspace"
        case .issues: "Issues"
        case .connections: "Connections"
        }
    }
}

/// The caller's role in this workspace, from the directory.
extension WorkspaceSession {
    var role: MemberRole? { directory.member(userID: user.id)?.role }
    var isAdmin: Bool { role?.canAdminister ?? false }

    func webSettingsURL(_ page: SettingsPage) -> URL {
        api.server.webSettingsURL(workspaceSlug: workspace.slug, tab: page.webTab)
    }
}

/// The notice admin-only pages show members, as on the web.
struct ReadOnlyNotice: View {
    var text: LocalizedStringKey = "Only owners and admins can change these settings."

    var body: some View {
        Section {
            Label(text, systemImage: "lock")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// A row that opens the same page in the web app.
struct OpenOnWebRow: View {
    let url: URL
    var title: LocalizedStringKey = "Open on the Web"

    var body: some View {
        Link(destination: url) {
            Label(title, systemImage: "safari")
        }
    }
}

/// The web palette as a row of swatches, plus the system colour well for anything else.
struct ColorSwatchPicker: View {
    @Binding var hex: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 10)], spacing: 10) {
                ForEach(SettingsPalette.colors, id: \.self) { color in
                    Button {
                        hex = color
                    } label: {
                        Circle()
                            .fill(Color(hex: color))
                            .frame(width: 30, height: 30)
                            .overlay {
                                if SettingsPalette.normalized(hex) == color {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(color))
                    .accessibilityAddTraits(SettingsPalette.normalized(hex) == color ? .isSelected : [])
                }
            }
            ColorPicker(
                "Custom colour",
                selection: Binding(
                    get: { Color(hex: hex) },
                    set: { hex = $0.hexString ?? hex }
                ),
                supportsOpacity: false)
        }
        .padding(.vertical, 4)
    }
}

extension Color {
    /// `#rrggbb` for the colour, in sRGB.
    var hexString: String? {
        let resolved = resolve(in: EnvironmentValues())
        func channel(_ value: Float) -> Int { Int((max(0, min(1, value)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", channel(resolved.red), channel(resolved.green), channel(resolved.blue))
    }
}

/// A coloured dot used in label, status and option rows.
struct ColorDot: View {
    let hex: String
    var size: CGFloat = 12

    var body: some View {
        Circle().fill(Color(hex: hex)).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Copies text and briefly says so.
struct CopyButton: View {
    let text: String
    var title: LocalizedStringKey = "Copy"
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
    }
}
