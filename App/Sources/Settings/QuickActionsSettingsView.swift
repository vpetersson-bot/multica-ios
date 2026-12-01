import MulticaKit
import SwiftUI

/// Saved prompts that run an agent on an issue in one tap. Anyone can keep
/// private ones; shared (public) ones are managed by owners and admins.
struct QuickActionsSettingsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: SettingsListStore<QuickAction>?
    @State private var query = ""
    @State private var editing: QuickActionEditorTarget?
    @State private var deleting: QuickAction?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Quick Actions")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Quick Action", systemImage: "plus") { editing = .new }
                    .disabled((store?.items.filter { !$0.isArchived }.count ?? 0) >= QuickAction.activeLimit)
            }
        }
        .task {
            if store == nil {
                let api = session.api
                store = SettingsListStore(order: QuickAction.ordered) { try await api.quickActionCatalog() }
            }
            await store?.refresh()
        }
        .sheet(item: $editing) { target in
            if let store { QuickActionEditorSheet(target: target, store: store) }
        }
    }

    private func content(_ store: SettingsListStore<QuickAction>) -> some View {
        let actions = store.items.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || ($0.targetName ?? "").localizedCaseInsensitiveContains(query)
        }
        let api = session.api
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            List(actions) { action in
                let canManage = action.canManage(userID: session.user.id, role: session.role)
                Button {
                    if canManage { editing = .edit(action) }
                } label: {
                    QuickActionRow(action: action)
                }
                .disabled(!canManage)
                .swipeActions {
                    if canManage {
                        Button("Delete", role: .destructive) { deleting = action }
                        Button(action.isArchived ? "Restore" : "Archive") {
                            let status = action.isArchived ? "active" : "archived"
                            Task {
                                await store.upsert {
                                    try await api.updateQuickAction(id: action.id, QuickActionWriteRequest(status: status))
                                }
                            }
                        }
                        .tint(action.isArchived ? .green : .orange)
                    }
                }
            }
            .searchable(text: $query, prompt: "Search quick actions")
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView(
                        "No quick actions", systemImage: "bolt",
                        description: Text("Save a prompt you send agents often, then run it from any issue."))
                }
            }
        }
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { action in
            Button("Delete Quick Action", role: .destructive) {
                Task { await store.remove(action.id) { try await api.deleteQuickAction(id: action.id) } }
            }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

private struct QuickActionRow: View {
    let action: QuickAction

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(action.name).foregroundStyle(action.isArchived ? .secondary : .primary)
                Image(systemName: action.visibility == .private ? "lock" : "person.2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(action.visibility == .private ? "Private" : "Shared")
                if action.isArchived { Text("Archived").font(.caption).foregroundStyle(.secondary) }
            }
            HStack(spacing: 8) {
                if let target = action.targetName, !target.isEmpty {
                    Label(target, systemImage: "sparkles")
                } else {
                    Text("Asks who to run it with")
                }
                if action.useCount > 0 { Text("Used \(action.useCount)×") }
                if action.targetMissing || (action.visibility == .public && action.target != nil && !action.targetPublic) {
                    Label("Target unavailable to everyone", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

enum QuickActionEditorTarget: Identifiable {
    case new
    case edit(QuickAction)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let action): action.id
        }
    }
}

private struct QuickActionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let target: QuickActionEditorTarget
    let store: SettingsListStore<QuickAction>
    @State private var name = ""
    @State private var description = ""
    @State private var prompt = ""
    @State private var runWith: ActorRef?
    @State private var visibility: QuickActionVisibility = .private

    private var original: QuickAction? {
        if case .edit(let action) = target { return action }
        return nil
    }

    private var validName: String? { SettingsName.validate(name, limit: QuickAction.nameLimit) }
    private var trimmedPrompt: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasToken: Bool { QuickAction.hasTemplateToken(prompt) }
    private var isValid: Bool {
        validName != nil && !trimmedPrompt.isEmpty && trimmedPrompt.count <= QuickAction.promptLimit && !hasToken
            && description.count <= QuickAction.descriptionLimit && (visibility == .private || session.isAdmin)
    }

    /// Only admins share actions; editing keeps whatever an action already is.
    private var visibilityChoices: [QuickActionVisibility] {
        session.isAdmin || original?.visibility == .public ? [.private, .public] : [.private]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical).lineLimit(1...3)
                }
                Section {
                    TextField(
                        "What should the agent do?", text: $prompt, prompt: desktopPrompt(Text("What should the agent do?")),
                        axis: .vertical
                    ).lineLimit(4...14).promptField()
                } header: {
                    Text("Prompt")
                } footer: {
                    if hasToken {
                        Text("Prompts can't contain {{…}} placeholders; the issue is passed to the agent automatically.").foregroundStyle(
                            .red)
                    } else {
                        Text("\(trimmedPrompt.count)/\(QuickAction.promptLimit)")
                    }
                }
                Section {
                    Picker("Run with", selection: $runWith) {
                        Text("Choose each time").tag(ActorRef?.none)
                        ForEach(directory.agents.filter { !$0.isArchived }) { agent in
                            Text(agent.name).tag(Optional(ActorRef(type: .agent, id: agent.id)))
                        }
                        ForEach(directory.squads) { squad in
                            Text(squad.name).tag(Optional(ActorRef(type: .squad, id: squad.id)))
                        }
                    }
                    Picker("Visibility", selection: $visibility) {
                        ForEach(visibilityChoices, id: \.self) { choice in
                            Text(choice == .private ? "Only me" : "Everyone in the workspace").tag(choice)
                        }
                    }
                } footer: {
                    Text("Shared quick actions must run with an agent every member can use.")
                }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "New Quick Action" : "Edit Quick Action")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!isValid || store.isMutating)
                }
            }
            .onAppear {
                guard let original else { return }
                name = original.name
                description = original.description
                prompt = original.prompt
                runWith = original.target
                visibility = original.visibility
            }
        }
        .macSheetFrame()
    }

    private func save() async {
        guard let validName else { return }
        let api = session.api
        let body = QuickActionWriteRequest(
            name: validName, description: description, target: .some(runWith), prompt: trimmedPrompt, visibility: visibility)
        let saved: QuickAction?
        if let original {
            saved = await store.upsert { try await api.updateQuickAction(id: original.id, body) }
        } else {
            saved = await store.upsert { try await api.createQuickAction(body) }
        }
        if saved != nil { dismiss() }
    }
}
