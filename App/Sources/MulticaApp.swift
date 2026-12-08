import MulticaKit
import SwiftUI

#if os(macOS)
    import AppKit
#endif

@main
struct MulticaApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
        @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    #endif

    init() {
        let model = Self.makeModel()
        _model = State(initialValue: model)
        guard !Self.isHostingUnitTests else { return }
        #if DEBUG
            MainThreadWatchdog.startIfRequested()
        #endif
        CrashReporting.start()
        // Created here rather than in a view so background launches (app
        // refresh, notification actions) find them before any scene appears.
        AppRouter.shared.attach(model)
        LocalNotifications.shared.configure()
        model.onSessionChange = { session in
            if let session {
                LocalNotifications.shared.watch(session)
                WidgetSync.shared.watch(session)
                Task { await LocalNotifications.shared.requestProvisionalAuthorization() }
            } else {
                LocalNotifications.shared.clearAll()
                WidgetSync.shared.clear()
            }
        }
    }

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
    static let mainWindowID = "main"

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            if Self.isHostingUnitTests {
                // Unit tests load into the app process; keep it inert so they don't hit the network or Keychain.
                Color.clear
            } else {
                RootView()
                    #if os(macOS)
                        .countsAsMainWindow()
                    #endif
                    .environment(model)
                    .environment(AppRouter.shared)
                    .task { if case .launching = model.phase { await model.restore() } }
                    .onOpenURL { AppRouter.shared.open($0) }
                    .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                        if let url = activity.webpageURL { AppRouter.shared.open(url) }
                    }
            }
        }
        #if os(iOS)
            .backgroundTask(.appRefresh(BackgroundSync.identifier)) {
                await BackgroundSync.run()
            }
        #endif
        .onChange(of: scenePhase) { _, phase in
            #if os(iOS)
                if phase == .background { BackgroundSync.schedule() }
            #endif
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
        #if os(macOS)
            .defaultSize(width: 1180, height: 780)
            .defaultWindowPlacement { _, context in
                Self.placement(width: 1180, height: 780, on: context.defaultDisplay)
            }
            // A launch with nothing restored opens one main window, never an issue window.
            .defaultLaunchBehavior(.presented)
            .commands {
                SidebarCommands()
                MulticaCommands()
            }
        #endif

        #if os(macOS)
            Settings {
                MacSettingsScene()
                    .environment(model)
            }

            WindowGroup("Issue", id: "issue", for: IssueRoute.self) { $route in
                MacIssueWindow(route: route)
                    .environment(model)
            }
            .defaultSize(width: 760, height: 820)
            .defaultWindowPlacement { _, context in
                Self.placement(width: 760, height: 820, on: context.defaultDisplay)
            }
            .defaultLaunchBehavior(.suppressed)
        #endif
    }

    #if os(macOS)
        /// A new window's preferred size, shrunk to the display's visible area
        /// and centred in it. Restored windows keep their saved frames.
        static func placement(width: CGFloat, height: CGFloat, on display: DisplayProxy) -> WindowPlacement {
            // SwiftUI's visible rect can be a few points taller than AppKit's
            // (e.g. 684 vs 681 pt on a 1024×768 display with the Dock shown),
            // which put the window's bottom edge under the Dock. Use the smaller.
            var visible = display.visibleRect
            if let screen = NSScreen.screens.first(where: { $0.frame.size == display.bounds.size }) ?? NSScreen.main {
                let appKit = screen.visibleFrame
                visible.size.height = min(visible.height, appKit.height)
                visible.size.width = min(visible.width, appKit.width)
            }
            let size = CGSize(width: min(width, visible.width), height: min(height, visible.height))
            let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            return WindowPlacement(origin, size: size)
        }
    #endif
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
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
            case .onboarding:
                OnboardingView()
            case .ready(let session):
                Group {
                    #if os(macOS)
                        MacMainView()
                    #else
                        MainTabView()
                    #endif
                }
                .environment(session)
                .environment(session.directory)
                .id(session.workspace.id)
            }
        }
        .environment(\.multicaServer, model.server)
        .preferredColorScheme(appearance.colorScheme)
        .animation(.default, value: phaseKey)
        // Invitations and invite links open over sign-in's later steps too;
        // inside a workspace, MainTabView presents them with its other sheets.
        .sheet(item: joinSheet) { sheet in
            if case .join(let link) = sheet { JoinWorkspaceView(link: link) }
        }
        .onChange(of: phaseKey, initial: true) { router.showPendingLink() }
        .onChange(of: model.pendingLinkReady) { router.showPendingLink() }
    }

    private var joinSheet: Binding<AppRouter.Sheet?> {
        Binding(
            get: {
                if case .ready = model.phase { return nil }
                if case .join = router.sheet { return router.sheet }
                return nil
            },
            set: { router.sheet = $0 })
    }

    private var phaseKey: String {
        switch model.phase {
        case .launching: "launching"
        case .signedOut: "signedOut"
        case .choosingWorkspace: "choosing"
        case .onboarding: "onboarding"
        case .ready(let session): "ready-\(session.workspace.id)"
        }
    }
}

struct MainTabView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(AppRouter.self) private var router
    @SceneStorage("selectedTab") private var selection: AppTab = .inbox

    var body: some View {
        TabView(selection: $selection) {
            Tab("Inbox", systemImage: "tray", value: AppTab.inbox) {
                InboxView()
            }
            .badge(session.inbox.unreadCount + session.agentAlerts.unreadCount)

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
                AutopilotsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .background { TabShortcuts(selection: $selection) }
        .routedSheets(router)
        .onChange(of: router.requestedTab, initial: true) { _, tab in
            guard let tab else { return }
            selection = tab
            router.requestedTab = nil
        }
        .imagePreviewHost()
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
