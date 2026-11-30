import MulticaKit
import SwiftUI

/// Every settings page, grouped like the web sidebar: Personal, Workspace,
/// Issues and Connections. Admin-only pages show a lock to members and open
/// read-only; guests see personal settings only.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @State private var confirmSignOut = false
    @State private var features = ServerFeatures()

    private var pages: [SettingsPage] {
        SettingsPage.visible(for: session.role).filter { page in
            switch page {
            case .plugins: features.pluginsEnabled
            case .billing: features.billingEnabled
            default: true
            }
        }
    }

    var body: some View {
        Form {
            Section {
                NavigationLink(value: SettingsPage.profile) {
                    HStack(spacing: 14) {
                        Avatar(name: session.user.name, path: session.user.avatarURL, size: 52)
                        VStack(alignment: .leading) {
                            Text(session.user.name).font(.headline)
                            Text(session.user.email).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            ForEach(SettingsPage.Group.allCases, id: \.self) { group in
                let rows = pages.filter { $0.group == group && $0 != .profile }
                if !rows.isEmpty {
                    Section {
                        if group == .workspace {
                            LabeledContent("Current", value: session.workspace.name)
                            if model.workspaces.count > 1 {
                                Button("Switch Workspace") { model.showWorkspacePicker() }
                            }
                        }
                        ForEach(rows) { page in
                            NavigationLink(value: page) { row(page) }
                        }
                    } header: {
                        Text(group.title)
                    }
                }
            }

            Section("Connection") {
                LabeledContent("Server", value: model.server.apiURL.host() ?? model.server.apiURL.absoluteString)
                if let info = model.serverInfo {
                    LabeledContent(
                        "Deployment", value: info.isSelfHosted ? String(localized: "Self-hosted") : String(localized: "Multica Cloud"))
                    if let version = info.serverVersion, !version.isEmpty {
                        LabeledContent("Server version", value: version)
                    }
                }
                LabeledContent("Live updates") {
                    Label(
                        session.isRealtimeConnected ? "Connected" : "Connecting…",
                        systemImage: session.isRealtimeConnected ? "bolt.fill" : "bolt.slash"
                    )
                    .foregroundStyle(session.isRealtimeConnected ? .green : .secondary)
                }
            }

            Section {
                Link(destination: model.server.webURL) {
                    Label("Open Multica on the Web", systemImage: "safari")
                }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            }

            Section {
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
            }
        }
        .desktopForm()
        .accessibilityIdentifier("settings.pages")
        .navigationTitle("Settings")
        .navigationDestination(for: SettingsPage.self) { page in
            destination(page)
        }
        .task { features = (try? await session.api.serverFeatures()) ?? features }
        .confirmationDialog("Sign out of Multica?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
        }
    }

    private func row(_ page: SettingsPage) -> some View {
        HStack {
            Label(page.title, systemImage: page.systemImage)
            if page.isAdminOnly, !session.isAdmin {
                Spacer()
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Admins only")
            }
        }
    }

    private func destination(_ page: SettingsPage) -> some View {
        SettingsPageView(page: page)
    }
}

/// The screen for one settings page, shared by the iOS settings list and
/// the Mac Settings window.
struct SettingsPageView: View {
    @Environment(WorkspaceSession.self) private var session
    let page: SettingsPage

    var body: some View {
        let canEdit = SettingsPage.canEdit(page, role: session.role)
        switch page {
        case .profile: ProfileSettingsView()
        case .preferences: PreferencesSettingsView()
        case .appearance: AppearanceSettingsView()
        case .notifications: NotificationSettingsView()
        case .shortcuts: KeyboardShortcutsView()
        case .voiceInput: VoiceInputSettingsView()
        case .tokens: TokensSettingsView()
        case .general: WorkspaceGeneralView(canEdit: canEdit)
        case .members: MembersSettingsView()
        case .billing: BillingSettingsView()
        case .workflows: WorkflowsSettingsView()
        case .labels: LabelsSettingsView()
        case .properties: PropertiesSettingsView(canEdit: canEdit)
        case .quickActions: QuickActionsSettingsView()
        case .code: CodeSettingsView(canEdit: canEdit)
        case .channels: ChannelsSettingsView()
        case .mcp: MCPSettingsView(canEdit: canEdit)
        case .plugins: PluginsSettingsView(canEdit: canEdit)
        }
    }
}
