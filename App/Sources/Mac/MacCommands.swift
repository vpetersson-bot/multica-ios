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
                    NavigationStack {
                        SettingsView()
                    }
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
            .frame(minWidth: 640, idealWidth: 720, minHeight: 520, idealHeight: 640)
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
        }
    }
#endif
