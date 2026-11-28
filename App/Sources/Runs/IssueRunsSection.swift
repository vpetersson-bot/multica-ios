import MulticaKit
import SwiftUI

/// The "Runs" section of issue detail: active runs with Stop, then the latest
/// finished ones, live over realtime. Hidden when the issue has never run.
struct IssueRunsSection: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: IssueRunsStore?
    let issueID: String

    /// Like the web sidebar: active runs always show, past runs fill the rest.
    private static let rowLimit = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let store, let runs = store.state.value, !runs.isEmpty {
                content(store)
            }
        }
        // Subscribed even while empty, so the first run appears live.
        .onRealtimeEvent(session, perform: { await store?.apply($0) }, onReconnect: { await store?.refresh() })
        .errorAlert(Binding(get: { store?.mutationError }, set: { if $0 == nil { store?.clearError() } }))
        .task {
            if store == nil { store = IssueRunsStore(api: session.api, issueID: issueID) }
            await store?.refresh()
        }
    }

    private func content(_ store: IssueRunsStore) -> some View {
        let active = store.activeRuns
        let past = Array(store.pastRuns.prefix(max(0, Self.rowLimit - active.count)))
        let total = active.count + store.pastRuns.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Runs").font(.headline)
                if !active.isEmpty {
                    Text("\(active.count) active")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.blue)
                }
                Spacer()
                if total > active.count + past.count {
                    NavigationLink {
                        IssueRunsListView(store: store)
                    } label: {
                        Text("All \(total)").font(.subheadline)
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(active + past) { task in
                    RunRow(task: task, isCancelling: store.cancelling.contains(task.id)) {
                        Task { await store.cancel(task) }
                    }
                    if task.id != (active + past).last?.id { Divider().padding(.leading, 40) }
                }
            }
            .padding(.horizontal, 12)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// One run: who, why, and its status. Opens the transcript; active runs have Stop.
struct RunRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var confirmingStop = false
    let task: AgentTask
    var isCancelling = false
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if task.status.hasTranscript {
                NavigationLink {
                    RunTranscriptView(task: task)
                } label: {
                    label
                }
                .buttonStyle(.plain)
            } else {
                label
            }
            if task.status.isActive {
                if isCancelling {
                    ProgressView().frame(width: 28, height: 28)
                } else {
                    Button("Stop Run", systemImage: "stop.circle") { confirmingStop = true }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(.red)
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 10)
        .stopRunConfirmation(isPresented: $confirmingStop, task: task, stop: cancel)
    }

    private var label: some View {
        let agent = directory.agent(id: task.agentID)
        return HStack(spacing: 10) {
            Avatar(name: agent?.name ?? "", path: agent?.avatarURL, isAgent: true, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.triggerDescription)
                    .font(.subheadline)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(agent?.name ?? String(localized: "Agent"))
                    if let finished = task.completedAt, task.status.isTerminal {
                        Text(verbatim: "·")
                        Text(finished.relative)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            TaskStatusLabel(task: task)
            if task.status.hasTranscript {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Every run on an issue, active first, with swipe to stop.
struct IssueRunsListView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var stopping: AgentTask?
    let store: IssueRunsStore

    var body: some View {
        List {
            if !store.activeRuns.isEmpty {
                Section("Active") {
                    ForEach(store.activeRuns) { task in
                        row(task)
                            .swipeActions {
                                Button("Stop", systemImage: "stop.circle") { stopping = task }
                                    .tint(.red)
                            }
                    }
                }
            }
            Section("History") {
                ForEach(store.pastRuns) { row($0) }
            }
        }
        .navigationTitle("Runs")
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .stopRunConfirmation(
            isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }), task: stopping
        ) {
            if let task = stopping { Task { await store.cancel(task) } }
        }
    }

    @ViewBuilder
    private func row(_ task: AgentTask) -> some View {
        if task.status.hasTranscript {
            NavigationLink {
                RunTranscriptView(task: task)
            } label: {
                RunListRow(task: task)
            }
        } else {
            RunListRow(task: task)
        }
    }
}

private struct RunListRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let task: AgentTask

    var body: some View {
        let agent = directory.agent(id: task.agentID)
        HStack(spacing: 10) {
            Avatar(name: agent?.name ?? "", path: agent?.avatarURL, isAgent: true, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.triggerDescription).lineLimit(2)
                Text((task.completedAt ?? task.createdAt)?.relative ?? agent?.name ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            TaskStatusLabel(task: task)
        }
    }
}
