import MulticaKit
import SwiftUI
import UIKit

struct ChatConversationView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: ChatConversationStore?
    @State private var draft = ""
    @State private var runTask: AgentTask?
    @FocusState private var inputFocused: Bool
    let chat: ChatSession

    /// The list's copy stays current with renames, pins and archiving.
    private var current: ChatSession { session.chats.session(id: chat.id) ?? chat }

    var body: some View {
        Group {
            if let store {
                conversation(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(current.title.isEmpty ? (directory.agent(id: chat.agentID)?.name ?? "") : current.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .chatSessionActions(current, in: session.chats)
        .navigationDestination(item: $runTask) { RunTranscriptView(task: $0) }
        .task {
            if store == nil { store = ChatConversationStore(api: session.api, session: chat) }
            await store?.refresh()
        }
    }

    private func conversation(_ store: ChatConversationStore) -> some View {
        LoadingContent(state: store.messages, retry: store.refresh) { messages in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(messages) { message in
                            MessageBubble(message: message, agentID: chat.agentID)
                                .id(message.id)
                                .contextMenu {
                                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.content }
                                    if let taskID = message.taskID, message.role == .assistant {
                                        Button("View Run", systemImage: "list.bullet.rectangle") {
                                            runTask = AgentTask(
                                                id: taskID, agentID: chat.agentID,
                                                status: message.failureReason == nil ? .completed : .failed,
                                                chatSessionID: chat.id)
                                        }
                                    }
                                }
                        }
                        ForEach(store.pending) { pending in
                            PendingBubble(message: pending) {
                                Task { await store.retry(pending) }
                            } discard: {
                                store.discard(pending)
                            }
                            .id(pending.id.uuidString)
                        }
                        if store.isAgentWorking {
                            VStack(alignment: .leading, spacing: 6) {
                                TypingIndicator()
                                if let taskID = store.pendingTask.taskID {
                                    Button("View live run", systemImage: "list.bullet.rectangle") {
                                        runTask = AgentTask(
                                            id: taskID, agentID: chat.agentID, status: store.pendingTask.status ?? .running,
                                            createdAt: store.pendingTask.createdAt, chatSessionID: chat.id)
                                    }
                                    .font(.caption)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("typing")
                        }
                    }
                    .padding()
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count + store.pending.count) {
                    // Row ids are plain `String`s; scrolling to an `Optional<String>` would not match them.
                    if let target = store.isAgentWorking ? "typing" : messages.last?.id {
                        withAnimation { proxy.scrollTo(target, anchor: .bottom) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if !store.quickActions.isEmpty {
                    QuickActionChips(actions: store.quickActions) { action in
                        Task { await store.send(action) }
                    }
                }
                ChatComposer(store: store, draft: $draft, focused: $inputFocused)
            }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
    }
}

struct MessageBubble: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let message: ChatMessage
    let agentID: String

    var body: some View {
        let isUser = message.role == .user
        HStack(alignment: .bottom, spacing: 8) {
            if isUser { Spacer(minLength: 48) }
            if !isUser {
                let agent = directory.agent(id: agentID)
                Avatar(name: agent?.name ?? "", path: agent?.avatarURL, isAgent: true, size: 26)
            }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                MarkdownText(source: message.content)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(isUser ? Color.white : Color.primary)
                    .background(
                        isUser ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                if let failure = message.failureReason, !failure.isEmpty {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                ForEach(message.attachments) { AttachmentView(attachment: $0) }
            }
            if !isUser { Spacer(minLength: 48) }
        }
    }
}

struct PendingBubble: View {
    let message: ChatConversationStore.PendingMessage
    let retry: () -> Void
    let discard: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 4) {
                Text(message.content)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(.white)
                    .background(Color.accentColor.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                if message.failed {
                    HStack {
                        Button("Retry", action: retry)
                        Button("Delete", role: .destructive, action: discard)
                    }
                    .font(.caption)
                } else {
                    Text("Sending…").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct TypingIndicator: View {
    var body: some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate * 4
            HStack(spacing: 4) {
                ForEach(0..<3) { index in
                    Circle()
                        .frame(width: 7, height: 7)
                        .opacity(0.3 + 0.7 * max(0, sin(phase - Double(index) * 0.8)))
                }
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.fill.tertiary, in: Capsule())
        .accessibilityLabel("Agent is working")
    }
}
