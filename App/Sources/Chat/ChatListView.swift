import MulticaKit
import SwiftUI

struct ChatListView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    // A conversation can also push a run transcript, beyond the chat route.
    @State private var path = NavigationPath()
    @Environment(\.sharedNavigationPath) private var sharedPath
    @State private var showAgentPicker = false
    @State private var errorMessage: String?
    @State private var renaming: ChatSession?

    private var chats: ChatSessionsStore { session.chats }

    var body: some View {
        if sharedPath != nil {
            list
        } else {
            NavigationStack(path: $path) {
                list
            }
        }
    }

    private func push(_ route: some Hashable) {
        if let sharedPath { sharedPath.wrappedValue.append(route) } else { path.append(route) }
    }

    private var isAtRoot: Bool { sharedPath?.wrappedValue.isEmpty ?? path.isEmpty }

    private var list: some View {
        LoadingContent(state: chats.state, retry: chats.refresh) { _ in
            List {
                ForEach(chats.visibleSessions) { chat in
                    NavigationLink(value: chat) {
                        ChatSessionRow(session: chat)
                    }
                    .chatSessionRowActions(chat, store: chats) { renaming = chat }
                }
                if !chats.archivedSessions.isEmpty {
                    NavigationLink {
                        ArchivedChatsView()
                    } label: {
                        Label("Archived Chats", systemImage: "archivebox")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if chats.visibleSessions.isEmpty {
                    ContentUnavailableView {
                        Label("No conversations", systemImage: "bubble.left.and.bubble.right")
                    } description: {
                        Text("Chat directly with any agent in this workspace.")
                    } actions: {
                        Button("Start a Chat") { showAgentPicker = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .navigationTitle("Chat")
        .toolbar {
            ToolbarItem(placement: .leadingBar) { AccountButton() }
            ToolbarItem(placement: .primaryAction) {
                Button("New Chat", systemImage: "square.and.pencil") { showAgentPicker = true }
            }
        }
        .refreshable { await chats.refresh() }
        .navigationDestination(for: ChatSession.self) { ChatConversationView(chat: $0) }
        .sheet(isPresented: $showAgentPicker) {
            AgentPickerView { agent in
                showAgentPicker = false
                Task {
                    do {
                        let chat = try await chats.startSession(agentID: agent.id)
                        push(chat)
                    } catch {
                        errorMessage = error.userMessage
                    }
                }
            }
        }
        .errorAlert($errorMessage)
        .renameChatAlert($renaming, store: chats)
        // A pushed conversation reports its own session errors.
        .errorAlert(Binding(get: { isAtRoot ? chats.mutationError : nil }, set: { if $0 == nil { chats.clearError() } }))
    }
}

/// Archived sessions; swipe to bring one back.
struct ArchivedChatsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var renaming: ChatSession?

    var body: some View {
        let chats = session.chats
        List(chats.archivedSessions) { chat in
            NavigationLink {
                ChatConversationView(chat: chat)
            } label: {
                ChatSessionRow(session: chat)
            }
            .chatSessionRowActions(chat, store: chats) { renaming = chat }
        }
        .listStyle(.plain)
        .overlay {
            if chats.archivedSessions.isEmpty {
                ContentUnavailableView("No archived chats", systemImage: "archivebox")
            }
        }
        .navigationTitle("Archived")
        .refreshable { await chats.refresh() }
        .renameChatAlert($renaming, store: chats)
    }
}

extension View {
    /// Swipe right to pin, left to archive, and the full set in the context menu.
    func chatSessionRowActions(_ chat: ChatSession, store: ChatSessionsStore, rename: @escaping () -> Void) -> some View {
        self
            .swipeActions(edge: .leading) {
                Button(
                    chat.pinned ? LocalizedStringKey("Unpin") : LocalizedStringKey("Pin"), systemImage: chat.pinned ? "pin.slash" : "pin"
                ) {
                    Task { await store.setPinned(!chat.pinned, for: chat) }
                }
                .tint(.orange)
            }
            .swipeActions(edge: .trailing) {
                let archived = chat.status == "archived"
                Button(
                    archived ? LocalizedStringKey("Unarchive") : LocalizedStringKey("Archive"),
                    systemImage: archived ? "tray.and.arrow.up" : "archivebox"
                ) {
                    Task { await store.setArchived(!archived, for: chat) }
                }
                .tint(.indigo)
            }
            .contextMenu {
                ChatSessionMenuItems(chat: chat, store: store, rename: rename)
            }
    }
}

struct ChatSessionRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let session: ChatSession

    var body: some View {
        let agent = directory.agent(id: session.agentID)
        HStack(spacing: 12) {
            Avatar(name: agent?.name ?? "", path: agent?.avatarURL, isAgent: true, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(session.title.isEmpty ? (agent?.name ?? String(localized: "Chat")) : session.title)
                        .font(.body.weight(session.hasUnread ? .semibold : .regular))
                        .lineLimit(1)
                    if session.pinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text((session.lastMessage?.createdAt ?? session.updatedAt).relative)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text(session.lastMessage?.content ?? agent?.name ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    if session.hasUnread {
                        Circle().fill(.tint).frame(width: 10, height: 10)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct AgentPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var search = ""
    let onSelect: (Agent) -> Void

    private var agents: [Agent] {
        directory.agents.filter { !$0.isArchived && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if agents.isEmpty {
                    emptyState
                } else {
                    List(agents) { agent in
                        Button {
                            onSelect(agent)
                        } label: {
                            HStack(spacing: 12) {
                                Avatar(name: agent.name, path: agent.avatarURL, isAgent: true, size: 36)
                                VStack(alignment: .leading) {
                                    Text(agent.name).font(.headline)
                                    if !agent.description.isEmpty {
                                        Text(agent.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                AvailabilityDot(availability: agent.runtimeAvailability)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("agent-picker.row")
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Chat With")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .macSheetFrame()
        .task {
            if !directory.agentsLoaded { await directory.refreshAgents() }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !directory.agentsLoaded {
            ProgressView("Loading agents…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            ContentUnavailableView {
                Label("No agents", systemImage: "person.crop.circle.badge.questionmark")
            } description: {
                Text("Create an agent in Team to chat with it.")
            } actions: {
                Button("Try Again") { Task { await directory.refreshAgents() } }
            }
        }
    }
}

struct AvailabilityDot: View {
    let availability: String?

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .accessibilityLabel(availability ?? "")
    }

    private var color: Color {
        switch availability {
        case "online"?: .green
        case "unstable"?: .orange
        case "offline"?: .gray
        default: .clear
        }
    }
}
