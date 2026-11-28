import MulticaKit
import SwiftUI
import UIKit

/// A run's transcript: the agent's messages, with each tool call as a
/// collapsible row. Streams while the run is live and can stop it.
struct RunTranscriptView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: RunTranscriptStore?
    @State private var confirmingStop = false
    let task: AgentTask

    var body: some View {
        Group {
            if let store {
                transcript(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(directory.agent(id: task.agentID)?.name ?? String(localized: "Run"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if store == nil { store = RunTranscriptStore(api: session.api, task: task) }
            await store?.refresh()
        }
    }

    private func transcript(_ store: RunTranscriptStore) -> some View {
        LoadingContent(state: store.messages, retry: store.refresh) { _ in
            let steps = store.steps
            ScrollViewReader { proxy in
                List {
                    Section {
                        RunSummary(task: store.task)
                    }
                    Section {
                        ForEach(steps) { step in
                            TranscriptStepRow(step: step, isLive: store.isLive)
                                .id(step.id)
                        }
                        if store.isLive {
                            Label("Working…", systemImage: "ellipsis")
                                .symbolEffect(.variableColor.iterative)
                                .foregroundStyle(.secondary)
                                .id("live")
                        }
                    } header: {
                        Text("Transcript")
                    } footer: {
                        if steps.isEmpty && !store.isLive {
                            if store.task.transcriptPurgedAt != nil {
                                Text("This run's log was cleared.")
                            } else {
                                Text("This run didn't record any output.")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .onChange(of: steps.count) {
                    // Follow the stream while it runs, like a terminal.
                    guard store.isLive else { return }
                    withAnimation { proxy.scrollTo("live", anchor: .bottom) }
                }
            }
        }
        .refreshable { await store.refresh() }
        .toolbar {
            if store.task.status.isActive {
                ToolbarItem(placement: .primaryAction) {
                    if store.isCancelling {
                        ProgressView()
                    } else {
                        Button("Stop Run", systemImage: "stop.circle") { confirmingStop = true }
                            .tint(.red)
                    }
                }
            }
        }
        .stopRunConfirmation(isPresented: $confirmingStop, task: store.task) {
            Task { await store.cancel() }
        }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

/// Status, trigger and timing at the top of a transcript.
private struct RunSummary: View {
    let task: AgentTask

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TaskStatusLabel(task: task).font(.subheadline)
                Spacer()
                if let start = task.startDate {
                    Text(start.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(task.triggerDescription)
                .font(.subheadline)
                .lineLimit(3)
            if let start = task.startedAt, let end = task.completedAt {
                Text("Ran for \(TaskStatusLabel.elapsed(from: start, to: end))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let reason = task.error ?? task.failureReason, !reason.isEmpty, task.status == .failed {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

/// One step: prose inline; thinking and tool calls collapsed until opened.
struct TranscriptStepRow: View {
    let step: TranscriptStep
    let isLive: Bool

    var body: some View {
        switch step {
        case .text(_, let content):
            MarkdownText(source: content)
                .font(.subheadline)
        case .thinking(_, let content):
            DisclosureGroup {
                Text(content)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } label: {
                Label("Thinking", systemImage: "brain")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        case .error(_, let content):
            Label(content, systemImage: "exclamationmark.octagon")
                .font(.subheadline)
                .foregroundStyle(.red)
        case .toolCall(_, let tool, let call, let result):
            ToolCallRow(tool: tool, call: call, result: result, isLive: isLive)
        }
    }
}

private struct ToolCallRow: View {
    let tool: String
    let call: TaskMessage?
    let result: TaskMessage?
    let isLive: Bool

    /// Long outputs are clipped on screen; the full text can still be copied.
    private static let displayLimit = 4000

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                if call?.detailsHidden == true || result?.detailsHidden == true {
                    Label("This agent hides its tool details from you.", systemImage: "eye.slash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let input = call?.inputJSON {
                    CodeBlock(title: String(localized: "Input"), text: input)
                }
                if let output = result?.output ?? result?.content, !output.isEmpty {
                    CodeBlock(
                        title: String(localized: "Output"),
                        text: output.count > Self.displayLimit ? String(output.prefix(Self.displayLimit)) + "\n…" : output,
                        copyText: output)
                    if result?.outputTruncated == true {
                        Text("The agent's output was cut short when it was recorded.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if result == nil {
                    Text(isLive ? "Running…" : "No result was recorded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        } label: {
            HStack(spacing: 8) {
                statusIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.isEmpty ? String(localized: "Tool call") : tool)
                        .font(.subheadline.weight(.medium))
                    if let summary = call?.inputSummary {
                        Text(summary)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if result != nil {
            Image(systemName: "checkmark.circle").foregroundStyle(.green)
        } else if isLive {
            ProgressView().controlSize(.small)
        } else {
            Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
        }
    }
}

private struct CodeBlock: View {
    let title: String
    let text: String
    var copyText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("Copy", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = copyText ?? text
                }
                .labelStyle(.iconOnly)
                .font(.caption)
                .buttonStyle(.borderless)
            }
            ScrollView(.horizontal) {
                Text(text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
            }
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}
