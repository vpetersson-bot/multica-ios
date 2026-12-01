import MulticaKit
import SwiftUI

struct AutopilotRoute: Hashable {
    let id: String
}

struct AutopilotsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: AutopilotsStore?
    // Run history pushes IssueRoute after AutopilotRoute in this same stack.
    @State private var path = NavigationPath()
    @Environment(\.sharedNavigationPath) private var sharedPath
    @State private var showNew = false

    var body: some View {
        Group {
            if sharedPath != nil {
                root
            } else {
                NavigationStack(path: $path) { root }
            }
        }
        .task {
            if store == nil { store = AutopilotsStore(api: session.api) }
            await store?.refresh()
        }
        .onRealtimeEvent(session) { event in
            await store?.apply(event)
        } onReconnect: {
            await store?.refresh()
        }
    }

    private var root: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Autopilots")
        .toolbar {
            ToolbarItem(placement: .leadingBar) { AccountButton() }
            ToolbarItem(placement: .primaryAction) {
                Button("New Autopilot", systemImage: "plus") { showNew = true }
                    .disabled(store == nil)
            }
        }
        .navigationDestination(for: AutopilotRoute.self) { route in
            if let store {
                AutopilotDetailView(autopilotID: route.id, list: store)
            }
        }
        .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
        .sheet(isPresented: $showNew) {
            if let store {
                AutopilotFormView(mode: .create) { draft in
                    guard let created = await store.create(draft) else { return false }
                    push(AutopilotRoute(id: created.id))
                    return true
                }
            }
        }
    }

    private func push(_ route: some Hashable) {
        if let sharedPath { sharedPath.wrappedValue.append(route) } else { path.append(route) }
    }

    private func content(_ store: AutopilotsStore) -> some View {
        LoadingContent(state: store.state, retry: store.refresh) { _ in
            List(store.visibleAutopilots) { autopilot in
                AutopilotRow(autopilot: autopilot, store: store)
                    #if !os(macOS)
                        // A hidden link makes the row open the detail while the toggle keeps its own taps.
                        .background {
                            NavigationLink(value: AutopilotRoute(id: autopilot.id)) { EmptyView() }
                            .opacity(0)
                        }
                    #endif
                    .swipeActions(edge: .leading) {
                        if autopilot.isWritable, autopilot.status == .active {
                            Button("Run Now", systemImage: "play.fill") { Task { await store.runNow(autopilot) } }
                                .tint(.green)
                        }
                    }
                    .contextMenu {
                        if autopilot.isWritable, autopilot.status == .active {
                            Button("Run Now", systemImage: "play.fill") { Task { await store.runNow(autopilot) } }
                        }
                    }
            }
            .overlay {
                if store.visibleAutopilots.isEmpty {
                    ContentUnavailableView {
                        Label("No autopilots", systemImage: "clock.arrow.2.circlepath")
                    } description: {
                        Text("Autopilots file issues for agents on a schedule or from a webhook.")
                    } actions: {
                        Button("New Autopilot") { showNew = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .refreshable { await store.refresh() }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

struct AutopilotRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let autopilot: Autopilot
    let store: AutopilotsStore

    private var isEnabled: Binding<Bool> {
        let autopilot = autopilot
        let store = store
        return Binding(
            get: { autopilot.status == .active },
            set: { enabled in Task { await store.setEnabled(enabled, for: autopilot) } }
        )
    }

    var body: some View {
        #if os(macOS)
            // On the Mac a toggle is a checkbox whose label takes the click, so
            // the title opens the detail and a separate switch pauses or resumes.
            HStack {
                NavigationLink(value: AutopilotRoute(id: autopilot.id)) {
                    summary.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Toggle("Enabled", isOn: isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!autopilot.isWritable)
            }
            .padding(.vertical, 2)
        #else
            Toggle(isOn: isEnabled) { summary }
                .disabled(!autopilot.isWritable)
                .padding(.vertical, 2)
        #endif
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(autopilot.title).font(.headline)
            ActorLabel(type: autopilot.assigneeType, id: autopilot.assigneeID, size: 16)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(autopilot.scheduleLine)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension Autopilot {
    /// "Next run in 5h", "Paused", or the trigger kinds.
    var scheduleLine: String {
        if status == .paused {
            return pauseReasonText.map { String(localized: "Paused · \($0)") } ?? String(localized: "Paused")
        }
        if let next = nextRunAt {
            return String(localized: "Next run \(next.relative)")
        }
        if let last = lastRunAt {
            return String(localized: "Last run \(last.relative)")
        }
        let kinds = triggerKinds.map { AutopilotTriggerKind(rawValue: $0).title }
        return kinds.isEmpty ? String(localized: "Manual") : kinds.joined(separator: ", ")
    }

    /// The system's reason for a pause, in words.
    var pauseReasonText: String? {
        guard let pauseReason, !pauseReason.isEmpty else { return nil }
        switch pauseReason {
        case "agent_runtime_required": return String(localized: "The agent needs a runtime")
        case "project_archived": return String(localized: "Its project is archived")
        default: return pauseReason.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

extension AutopilotTriggerKind {
    var title: String {
        switch self {
        case .schedule: String(localized: "Schedule")
        case .webhook: String(localized: "Webhook")
        case .api: String(localized: "API")
        default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var systemImage: String {
        switch self {
        case .schedule: "clock"
        case .webhook: "link"
        default: "terminal"
        }
    }
}
