import MulticaKit
import SwiftUI

@main
struct MulticaApp: App {
    @State private var model = AppModel(
        // UI tests start signed out with nothing persisted between runs.
        credentials: ProcessInfo.processInfo.arguments.contains("-ui-testing")
            ? InMemoryCredentialStore() as any CredentialStore : KeychainCredentialStore(),
        clientVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    )
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.restore() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard case .ready(let session) = model.phase else { return }
            Task {
                switch phase {
                case .background: await session.pause()
                case .active:
                    await model.renewSessionIfDue()
                    await session.resume()
                default: break
                }
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                ProgressView()
                    .controlSize(.large)
            case .signedOut:
                SignInView()
            case .choosingWorkspace(let workspaces):
                NavigationStack {
                    WorkspacePickerView(workspaces: workspaces)
                }
            case .ready(let session):
                MainTabView()
                    .environment(session)
                    .environment(session.directory)
                    .id(session.workspace.id)
            }
        }
        .animation(.default, value: phaseKey)
    }

    private var phaseKey: String {
        switch model.phase {
        case .launching: "launching"
        case .signedOut: "signedOut"
        case .choosingWorkspace: "choosing"
        case .ready(let session): "ready-\(session.workspace.id)"
        }
    }
}

struct MainTabView: View {
    @Environment(WorkspaceSession.self) private var session
    @SceneStorage("selectedTab") private var selection: AppTab = .inbox

    var body: some View {
        TabView(selection: $selection) {
            Tab("Inbox", systemImage: "tray", value: AppTab.inbox) {
                NavigationStack { InboxView() }
            }
            .badge(session.inbox.unreadCount)

            Tab("My Issues", systemImage: "checklist", value: AppTab.myIssues) {
                NavigationStack { MyIssuesView() }
            }

            Tab("Chat", systemImage: "bubble.left.and.text.bubble.right", value: AppTab.chat) {
                ChatListView()
            }
            .badge(session.chats.unreadCount)

            Tab("Projects", systemImage: "square.stack.3d.up", value: AppTab.projects) {
                NavigationStack { ProjectsView() }
            }

            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

enum AppTab: String, Hashable {
    case inbox, myIssues, chat, projects, settings
}
