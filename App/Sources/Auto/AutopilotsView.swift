import MulticaKit
import SwiftUI

struct AutopilotsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: AutopilotsStore?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Autopilots")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AccountButton() }
        }
        .task {
            if store == nil { store = AutopilotsStore(api: session.api) }
            await store?.refresh()
        }
    }

    private func content(_ store: AutopilotsStore) -> some View {
        LoadingContent(state: store.state, retry: store.refresh) { _ in
            List(store.visibleAutopilots) { autopilot in
                AutopilotRow(autopilot: autopilot, store: store)
                    .swipeActions(edge: .leading) {
                        Button("Run Now", systemImage: "play.fill") { Task { await store.runNow(autopilot) } }
                            .tint(.green)
                    }
                    .contextMenu {
                        Button("Run Now", systemImage: "play.fill") { Task { await store.runNow(autopilot) } }
                    }
            }
            .overlay {
                if store.visibleAutopilots.isEmpty {
                    ContentUnavailableView(
                        "No autopilots",
                        systemImage: "clock.arrow.2.circlepath",
                        description: Text("Autopilots file issues for agents on a schedule or from a webhook.")
                    )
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
        Toggle(isOn: isEnabled) {
            VStack(alignment: .leading, spacing: 4) {
                Text(autopilot.title).font(.headline)
                ActorLabel(type: autopilot.assigneeType, id: autopilot.assigneeID, size: 16)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(schedule)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var schedule: String {
        if autopilot.status == .paused {
            return autopilot.pauseReason.map { String(localized: "Paused · \($0)") } ?? String(localized: "Paused")
        }
        if let next = autopilot.nextRunAt {
            return String(localized: "Next run \(next.relative)")
        }
        if let last = autopilot.lastRunAt {
            return String(localized: "Last run \(last.relative)")
        }
        let kinds = autopilot.triggerKinds.map { $0.replacingOccurrences(of: "_", with: " ") }
        return kinds.isEmpty ? String(localized: "Manual") : kinds.joined(separator: ", ").capitalized
    }
}
