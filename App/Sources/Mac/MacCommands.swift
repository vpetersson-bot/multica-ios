#if os(macOS)
    import MulticaKit
    import SwiftUI

    /// The menu bar: File › New Issue (⌘N), View › Refresh (⌘R), and a Go menu
    /// with Search (⌘K) and the sidebar sections (⌘1–⌘5). Commands act on the
    /// frontmost main window.
    struct MulticaCommands: Commands {
        @FocusedValue(\.macWindowActions) private var actions
        @Environment(\.openWindow) private var openWindow

        var body: some Commands {
            CommandGroup(replacing: .newItem) {
                Button("New Issue") { actions?.showNewIssue = true }
                    .keyboardShortcut("n")
                    .disabled(actions == nil)
                Button("New Window") { openWindow(id: MulticaApp.mainWindowID) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(after: .sidebar) {
                Button("Refresh") { actions?.refresh() }
                    .keyboardShortcut("r")
                    .disabled(actions == nil)
                Divider()
            }
            CommandMenu("Go") {
                Button("Search…") { actions?.showSearch = true }
                    .keyboardShortcut("k")
                    .disabled(actions == nil)
                Divider()
                go("Inbox", to: .inbox, key: "1")
                go("All Issues", to: .work(.view(.allIssues)), key: "2")
                go("Chat", to: .chat, key: "3")
                go("Team", to: .team, key: "4")
                go("Autopilots", to: .autopilots, key: "5")
                go("My Work", to: .work(.view(.myWork)), key: "m", modifiers: [.command, .shift])
            }
        }

        private func go(
            _ title: LocalizedStringKey, to section: MacSection, key: KeyEquivalent, modifiers: EventModifiers = .command
        ) -> some View {
            Button(title) { actions?.section = section }
                .keyboardShortcut(key, modifiers: modifiers)
                .disabled(actions == nil)
        }
    }

    /// The Settings window (⌘,), with the same pages as Settings on iOS.
    struct MacSettingsScene: View {
        @Environment(AppModel.self) private var model

        var body: some View {
            Group {
                if case .ready(let session) = model.phase {
                    MacSettingsView()
                        .environment(session)
                        .environment(session.directory)
                        .id(session.workspace.id)
                } else {
                    ContentUnavailableView(
                        "Not Signed In", systemImage: "gearshape",
                        description: Text("Sign in to a workspace to change its settings."))
                }
            }
            .environment(\.multicaServer, model.server)
            .frame(minWidth: 760, idealWidth: 860, minHeight: 540, idealHeight: 640)
            .formStyle(.grouped)
        }
    }

    /// Settings the Mac way: the pages in a sidebar, grouped as on iOS, with
    /// the account, server and Sign Out at the foot of the sidebar.
    private struct MacSettingsView: View {
        @Environment(AppModel.self) private var model
        @Environment(WorkspaceSession.self) private var session
        @State private var selection: SettingsPage? = .profile
        @State private var features = ServerFeatures()
        @State private var confirmSignOut = false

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
            NavigationSplitView {
                List(selection: $selection) {
                    ForEach(SettingsPage.Group.allCases, id: \.self) { group in
                        let rows = pages.filter { $0.group == group }
                        if !rows.isEmpty {
                            Section {
                                ForEach(rows) { page in
                                    Label(page.title, systemImage: page.systemImage).tag(page)
                                }
                            } header: {
                                Text(group.title)
                            }
                        }
                    }
                }
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
                .safeAreaInset(edge: .bottom, spacing: 0) { account }
            } detail: {
                NavigationStack {
                    if let selection {
                        SettingsPageView(page: selection)
                    } else {
                        ContentUnavailableView("Choose a Setting", systemImage: "gearshape")
                    }
                }
                .id(selection)
            }
            .task { features = (try? await session.api.serverFeatures()) ?? features }
            .confirmationDialog("Sign out of Multica?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
            }
        }

        private var account: some View {
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                HStack(spacing: 8) {
                    Avatar(name: session.user.name, path: session.user.avatarURL, size: 24)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.user.name).font(.callout).lineLimit(1)
                        Text(session.workspace.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") { confirmSignOut = true }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Sign Out…")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
    }

    /// One issue in its own window, opened from an issue's context menu.
    struct MacIssueWindow: View {
        @Environment(AppModel.self) private var model
        @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
        let route: IssueRoute?

        var body: some View {
            Group {
                if case .ready(let session) = model.phase, let route {
                    NavigationStack {
                        IssueDetailView(issueID: route.id)
                            .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
                    }
                    .imagePreviewHost()
                    .environment(session)
                    .environment(session.directory)
                    .id(session.workspace.id)
                } else {
                    ContentUnavailableView("No Issue", systemImage: "exclamationmark.bubble")
                }
            }
            .environment(\.multicaServer, model.server)
            .preferredColorScheme(appearance.colorScheme)
            .frame(minWidth: 480, minHeight: 480)
            .formStyle(.grouped)
        }
    }
#endif
