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

    private static let isHostingUnitTests = NSClassFromString("XCTestCase") != nil

    var body: some Scene {
        WindowGroup {
            if Self.isHostingUnitTests {
                // Unit tests load into the app process; keep it inert so they don't hit the network or Keychain.
                Color.clear
            } else {
                RootView()
                    .environment(model)
                    .task { await model.restore() }
            }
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

            Tab("Work", systemImage: "checklist", value: AppTab.work) {
                NavigationStack { WorkView() }
            }

            Tab("Chat", systemImage: "bubble.left.and.text.bubble.right", value: AppTab.chat) {
                ChatListView()
            }
            .badge(session.chats.unreadCount)

            Tab("Team", systemImage: "person.2", value: AppTab.team) {
                NavigationStack { TeamView() }
            }

            Tab("Auto", systemImage: "clock.arrow.2.circlepath", value: AppTab.auto) {
                NavigationStack { AutopilotsView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

enum AppTab: String, Hashable {
    case inbox, work, chat, team, auto
}
