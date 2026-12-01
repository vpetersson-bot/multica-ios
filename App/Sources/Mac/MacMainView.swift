#if os(macOS)
    import MulticaKit
    import SwiftUI

    /// What the Mac sidebar has selected.
    enum MacSection: Hashable {
        case inbox, chat, team, autopilots
        case work(WorkDestination)
    }

    /// Window state that the menu bar commands act on. Each main window
    /// publishes its own through `focusedSceneValue`, so a command goes to the
    /// frontmost window.
    @MainActor
    @Observable
    final class MacWindowActions {
        var section: MacSection = .inbox {
            didSet {
                navigationGeneration += 1
                // The detail column's one stack starts empty in each section.
                detailPath = NavigationPath()
            }
        }
        /// The detail column's single navigation path, shared by every section.
        /// One path type for the column means a section switch never compares
        /// paths of different types, which crashed SwiftUI.
        var detailPath = NavigationPath()
        /// Even a rapid A → B → A switch must create a fresh stack identity.
        private(set) var navigationGeneration = 0
        var showNewIssue = false
        var showSearch = false
        private(set) var refreshCount = 0

        func refresh() { refreshCount += 1 }

        func followNavigationRequest(_ router: AppRouter) {
            guard let tab = router.requestedTab else { return }
            showSearch = false
            showNewIssue = false
            switch tab {
            case .inbox: section = .inbox
            case .chat: section = .chat
            case .team: section = .team
            case .auto: section = .autopilots
            case .work: section = .work(router.requestedWork ?? .view(.allIssues))
            }
            router.requestedTab = nil
            router.requestedWork = nil
            guard tab == .inbox, let issue = router.pendingInboxIssue else {
                router.pendingInboxIssue = nil
                return
            }
            detailPath = NavigationPath()
            let generation = navigationGeneration
            // Let the newly selected section mount before pushing a route.
            DispatchQueue.main.async {
                guard self.navigationGeneration == generation, router.pendingInboxIssue == issue else { return }
                router.pendingInboxIssue = nil
                self.detailPath.append(issue)
            }
        }
    }

    extension FocusedValues {
        @Entry var macWindowActions: MacWindowActions?
    }

    /// The Mac window: one sidebar with the inbox, chat, Work views, pins and
    /// projects, Team and Autopilots, and the selection beside it. This takes
    /// the place of the iOS tab bar.
    struct MacMainView: View {
        @Environment(WorkspaceSession.self) private var session
        @Environment(AppRouter.self) private var router
        @State private var actions = MacWindowActions()
        @State private var stores: WorkStores?

        var body: some View {
            Group {
                if let stores {
                    MacSplitView(actions: actions)
                        .environment(stores.views)
                        .environment(stores.pins)
                        .environment(stores.search)
                        .onRealtimeEvent(session) { event in
                            await stores.views.apply(event)
                            await stores.pins.apply(event)
                        } onReconnect: {
                            await stores.refresh()
                        }
                } else {
                    ProgressView()
                }
            }
            .frame(minWidth: 860, minHeight: 560)
            .imagePreviewHost()
            // The iOS forms read best as grouped sections, like System Settings.
            .formStyle(.grouped)
            .focusedSceneValue(\.macWindowActions, actions)
            .routedSheets(router)
            .onChange(of: router.requestedTab, initial: true) {
                actions.followNavigationRequest(router)
            }
            .task {
                if stores == nil {
                    let created = WorkStores(session: session)
                    stores = created
                    await created.refresh()
                }
            }
            .onChange(of: actions.refreshCount) {
                Task {
                    await session.refreshAll()
                    await stores?.refresh()
                }
            }
        }
    }

    private struct MacSplitView: View {
        @Bindable var actions: MacWindowActions
        @Environment(WorkspaceSession.self) private var session
        @Environment(WorkspaceDirectory.self) private var directory
        @Environment(SavedViewsStore.self) private var views
        @Environment(PinsStore.self) private var pins

        private var activeProjects: [Project] {
            directory.projects
                .filter { $0.archivedAt == nil && $0.status != .completed && $0.status != .cancelled }
                .sorted { $0.updatedAt > $1.updatedAt }
        }

        var body: some View {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
            } detail: {
                // One stack for the whole column, bound to a type-erased path
                // that resets on every section switch; sections push onto it
                // through the environment instead of hosting their own stacks.
                NavigationStack(path: $actions.detailPath) {
                    detail.id(actions.navigationGeneration)
                }
                .environment(\.sharedNavigationPath, $actions.detailPath)
            }
            .sheet(isPresented: $actions.showNewIssue) {
                NewIssueView(defaultAssignee: ActorRef(type: .member, id: session.user.id)) { _ in }
            }
            .sheet(isPresented: $actions.showSearch) {
                GlobalSearchView()
                    .frame(minWidth: 520, minHeight: 480)
            }
        }

        private var selection: Binding<MacSection?> {
            Binding(
                get: { actions.section },
                set: { if let section = $0 { actions.section = section } })
        }

        private var sidebar: some View {
            List(selection: selection) {
                Section {
                    Label("Inbox", systemImage: "tray")
                        .badge(session.inbox.unreadCount)
                        .tag(MacSection.inbox)
                    Label("Chat", systemImage: "bubble.left.and.text.bubble.right")
                        .badge(session.chats.unreadCount)
                        .tag(MacSection.chat)
                }
                if !pins.pins.isEmpty {
                    Section("Pinned") {
                        ForEach(pins.sortedPins) { pin in
                            MacPinRow(pin: pin)
                        }
                    }
                }
                Section("Views") {
                    ForEach(BuiltinIssueView.allCases) { view in
                        Label(view.title, systemImage: view.systemImage)
                            .tag(MacSection.work(.view(view)))
                    }
                    ForEach(views.sortedViews) { view in
                        SavedViewLabel(view: view)
                            .tag(MacSection.work(.savedView(view.id)))
                            .contextMenu { PinButton(type: .view, id: view.id) }
                    }
                }
                Section("Projects") {
                    ForEach(activeProjects.prefix(8)) { project in
                        Label {
                            Text(project.title)
                        } icon: {
                            Text(project.icon ?? "📁")
                        }
                        .tag(MacSection.work(.project(project)))
                        .contextMenu { PinButton(type: .project, id: project.id) }
                    }
                    Label("All Projects", systemImage: "square.stack.3d.up")
                        .tag(MacSection.work(.allProjects))
                }
                Section("Workspace") {
                    Label("Team", systemImage: "person.2")
                        .tag(MacSection.team)
                    Label("Autopilots", systemImage: "clock.arrow.2.circlepath")
                        .tag(MacSection.autopilots)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle(session.workspace.name)
        }

        @ViewBuilder private var detail: some View {
            switch actions.section {
            case .inbox:
                InboxView()
            case .chat:
                ChatListView()
            case .team:
                TeamView()
            case .autopilots:
                AutopilotsView()
            case .work(let destination):
                WorkDestinationView(destination: destination)
                    .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
                    .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
                    .id(destination)
            }
        }
    }

    /// A pinned issue, project or view in the Mac sidebar.
    private struct MacPinRow: View {
        @Environment(WorkspaceDirectory.self) private var directory
        @Environment(SavedViewsStore.self) private var views
        @Environment(PinsStore.self) private var pins
        let pin: PinnedItem

        var body: some View {
            Group {
                switch pin.itemType {
                case .issue:
                    Group {
                        if let issue = pins.issues[pin.itemID] {
                            Label {
                                Text(issue.title).lineLimit(1)
                            } icon: {
                                StatusIcon(definition: directory.statusDefinition(for: issue.status))
                            }
                        } else {
                            Label("Issue", systemImage: "circle.dashed")
                        }
                    }
                    .tag(MacSection.work(.issue(pin.itemID)))
                case .project:
                    if let project = directory.project(id: pin.itemID) {
                        Label {
                            Text(project.title).lineLimit(1)
                        } icon: {
                            Text(project.icon ?? "📁")
                        }
                        .tag(MacSection.work(.project(project)))
                    }
                case .view:
                    if let view = views.view(id: pin.itemID) {
                        SavedViewLabel(view: view)
                            .tag(MacSection.work(.savedView(view.id)))
                    }
                default:
                    EmptyView()
                }
            }
            .contextMenu { PinButton(type: pin.itemType, id: pin.itemID) }
        }
    }
#endif
