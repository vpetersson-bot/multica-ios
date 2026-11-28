import MulticaKit
import SwiftUI

@main
struct MulticaApp: App {
    @State private var model = MulticaApp.makeModel()
    @Environment(\.scenePhase) private var scenePhase

    private static func makeModel() -> AppModel {
        let arguments = ProcessInfo.processInfo.arguments
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        #if DEBUG
            if arguments.contains("-ui-demo") {
                return AppModel(
                    credentials: InMemoryCredentialStore(DemoData.session), transport: DemoTransport(),
                    webSocketConnector: DemoWebSocketConnector(), clientVersion: version)
            }
        #endif
        // UI tests start signed out with nothing persisted between runs.
        let credentials: any CredentialStore =
            arguments.contains("-ui-testing") ? InMemoryCredentialStore() : KeychainCredentialStore()
        return AppModel(credentials: credentials, clientVersion: version)
    }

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
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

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
        .environment(\.multicaServer, model.server)
        .preferredColorScheme(appearance.colorScheme)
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
                InboxView()
            }
            .badge(session.inbox.unreadCount)

            Tab("Work", systemImage: "checklist", value: AppTab.work) {
                WorkView()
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
        .background { TabShortcuts(selection: $selection) }
    }
}

/// ⌘1–⌘5 switch tabs with a hardware keyboard, listed in Settings › Keyboard Shortcuts.
private struct TabShortcuts: View {
    @Binding var selection: AppTab

    var body: some View {
        ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, tab in
            Button(tab.title) { selection = tab }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
}

enum AppTab: String, Hashable, CaseIterable {
    case inbox, work, chat, team, auto

    var title: LocalizedStringKey {
        switch self {
        case .inbox: "Inbox"
        case .work: "Work"
        case .chat: "Chat"
        case .team: "Team"
        case .auto: "Auto"
        }
    }
}
