import MulticaKit
import SwiftUI

/// Creates an agent, either from a blank form or by describing it to the
/// workspace's builder agent, which drafts the configuration.
struct NewAgentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var runtimes: RuntimesStore?
    @State private var skills: SkillsStore?
    @State private var runtimeID: String?
    let flow: NewAgentFlow

    var body: some View {
        NavigationStack {
            Group {
                if let runtimes, let skills {
                    LoadingContent(state: runtimes.state, retry: runtimes.refresh) { _ in
                        let usable = bindable(runtimes.runtimes)
                        if usable.isEmpty {
                            ContentUnavailableView(
                                "No runtime available", systemImage: "desktopcomputer",
                                description: Text("Agents run on a runtime. Start the Multica daemon on a machine, then try again."))
                        } else {
                            switch flow {
                            case .manual:
                                ManualAgentForm(runtimes: usable, skills: skills, runtimeID: $runtimeID) { dismiss() }
                            case .assisted:
                                AgentBuilderView(runtimes: usable, skills: skills, runtimeID: $runtimeID) { dismiss() }
                            }
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(flow == .manual ? "New Agent" : "Create with AI")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .macSheetFrame()
        .task {
            if runtimes == nil {
                runtimes = RuntimesStore(api: session.api)
                skills = SkillsStore(api: session.api)
            }
            await runtimes?.refresh()
            await skills?.refresh()
            if runtimeID == nil, let runtimes {
                runtimeID = bindable(runtimes.runtimes).first(where: \.isOnline)?.id ?? bindable(runtimes.runtimes).first?.id
            }
        }
    }

    private func bindable(_ list: [AgentRuntime]) -> [AgentRuntime] {
        let permissions = session.teamPermissions(directory)
        return list.filter { permissions.canBind(to: $0) }
    }
}

private struct RuntimeChoice: View {
    let runtimes: [AgentRuntime]
    @Binding var runtimeID: String?

    var body: some View {
        Picker("Runtime", selection: $runtimeID) {
            ForEach(runtimes) { runtime in
                Text("\(runtime.displayName)\(runtime.isOnline ? "" : " · offline")").tag(Optional(runtime.id))
            }
        }
    }
}

/// The blank form: name, description, runtime, access, instructions and skills.
struct ManualAgentForm: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var name = ""
    @State private var description = ""
    @State private var instructions = ""
    @State private var access: AgentAccess = .workspace
    @State private var memberIDs: Set<String> = []
    @State private var skillIDs: Set<String> = []
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool
    let runtimes: [AgentRuntime]
    let skills: SkillsStore
    @Binding var runtimeID: String?
    let onCreated: () -> Void

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .focused($nameFocused)
                    .accessibilityIdentifier("agent-name")
                TextField("Description", text: $description, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section {
                RuntimeChoice(runtimes: runtimes, runtimeID: $runtimeID)
            } footer: {
                Text("The machine and agent CLI it runs on. You can change it later.")
            }
            Section("Who can use it") {
                AgentAccessPicker(access: $access, memberIDs: $memberIDs)
            }
            Section("Instructions") {
                TextField(
                    "What should this agent do, and how?", text: $instructions,
                    prompt: desktopPrompt(Text("What should this agent do, and how?")), axis: .vertical
                )
                .promptField()
                .lineLimit(4...12)
            }
            Section("Skills") {
                ForEach(skills.skills()) { skill in
                    Toggle(
                        skill.name,
                        isOn: Binding(
                            get: { skillIDs.contains(skill.id) },
                            set: { if $0 { skillIDs.insert(skill.id) } else { skillIDs.remove(skill.id) } }))
                }
                if skills.skills().isEmpty {
                    Text("No skills in this workspace yet.").foregroundStyle(.secondary)
                }
            }
        }
        .desktopForm()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") { create() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || runtimeID == nil || isSaving)
            }
        }
        .onAppear { nameFocused = true }
        .errorAlert($errorMessage)
    }

    private func create() {
        guard let runtimeID else { return }
        var draft = AgentDraft()
        draft.name = name
        draft.description = description
        draft.instructions = instructions
        draft.access = access
        draft.memberIDs = Array(memberIDs).sorted()
        draft.skillIDs = Array(skillIDs).sorted()
        let request = draft.createRequest(runtimeID: runtimeID)
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                _ = try await session.api.createAgent(request)
                await directory.refresh()
                onCreated()
            } catch {
                errorMessage = error.userMessage
            }
        }
    }
}

/// Describe the agent; the builder drafts it; review and create.
struct AgentBuilderView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var builder: AgentBuilderStore?
    @State private var message = ""
    @State private var reviewing = false
    let runtimes: [AgentRuntime]
    let skills: SkillsStore
    @Binding var runtimeID: String?
    let onCreated: () -> Void

    var body: some View {
        Group {
            if let builder, builder.session != nil {
                conversation(builder)
            } else {
                start
            }
        }
        .navigationDestination(isPresented: $reviewing) {
            if let builder { AgentDraftReview(builder: builder, skills: skills.skills(), onCreated: onCreated) }
        }
    }

    private var start: some View {
        Form {
            Section {
                RuntimeChoice(runtimes: runtimes, runtimeID: $runtimeID)
            } footer: {
                Text("The builder runs on this runtime, and so will the new agent.")
            }
            Section {
                Button {
                    begin()
                } label: {
                    if builder?.isStarting == true {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("Start", systemImage: "sparkles").frame(maxWidth: .infinity)
                    }
                }
                .disabled(runtimeID == nil || builder?.isStarting == true)
            }
        }
        .desktopForm()
        .errorAlert(Binding(get: { builder?.errorMessage }, set: { if $0 == nil { builder?.clearError() } }))
    }

    private func conversation(_ builder: AgentBuilderStore) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                List {
                    if builder.transcript.isEmpty {
                        Text("Describe the agent you want: what it works on, how it should behave, and who should use it.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(builder.transcript) { turn in
                        HStack {
                            if turn.isUser { Spacer(minLength: 40) }
                            Text(turn.text)
                                .padding(10)
                                .background(
                                    turn.isUser ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12),
                                    in: .rect(cornerRadius: 12)
                                )
                                .textSelection(.enabled)
                            if !turn.isUser { Spacer(minLength: 40) }
                        }
                        .listRowSeparator(.hidden)
                        .id(turn.id)
                    }
                    if builder.isAwaitingReply {
                        ProgressView().listRowSeparator(.hidden)
                    }
                    if !builder.draft.name.isEmpty {
                        Section("Draft") {
                            LabeledContent("Name", value: builder.draft.name)
                            if !builder.draft.description.isEmpty { Text(builder.draft.description).font(.callout) }
                            Button("Review and Create", systemImage: "checkmark.circle") { reviewing = true }
                        }
                    }
                }
                .listStyle(.plain)
                .onChange(of: builder.transcript.count) {
                    if let last = builder.transcript.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message the builder", text: $message, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("builder-composer")
                Button {
                    let text = message
                    message = ""
                    Task {
                        if await builder.send(text) { await builder.waitForReply() } else { message = text }
                    }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || builder.isAwaitingReply)
                .accessibilityLabel(Text("Send"))
            }
            .padding()
            .background(.bar)
        }
        .onRealtimeEvent(session) { event in
            if event.domain == "chat" { await builder.refresh() }
        } onReconnect: {
            await builder.refresh()
        }
        .errorAlert(Binding(get: { builder.errorMessage }, set: { if $0 == nil { builder.clearError() } }))
    }

    private func begin() {
        guard let runtime = runtimes.first(where: { $0.id == runtimeID }) else { return }
        let store = builder ?? AgentBuilderStore(api: session.api)
        builder = store
        Task { await store.start(runtime: runtime, skills: skills.skills(), members: directory.members) }
    }
}

/// The builder's draft, editable before creating the agent.
struct AgentDraftReview: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Bindable var builder: AgentBuilderStore
    @State private var isSaving = false
    let skills: [SkillSummary]
    let onCreated: () -> Void

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $builder.draft.name)
                TextField("Description", text: $builder.draft.description, axis: .vertical).lineLimit(2...4)
            }
            Section("Who can use it") {
                AgentAccessPicker(
                    access: $builder.draft.access,
                    memberIDs: Binding(get: { Set(builder.draft.memberIDs) }, set: { builder.draft.memberIDs = Array($0).sorted() }))
            }
            Section("Instructions") {
                TextField("Instructions", text: $builder.draft.instructions, axis: .vertical).lineLimit(4...16)
            }
            if !builder.draft.skillIDs.isEmpty {
                Section("Skills") {
                    ForEach(builder.draft.skillIDs, id: \.self) { id in
                        Text(skills.first { $0.id == id }?.name ?? id)
                    }
                }
            }
        }
        .desktopForm()
        .navigationTitle("Review Agent")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    isSaving = true
                    Task {
                        defer { isSaving = false }
                        if await builder.create() != nil {
                            await directory.refresh()
                            onCreated()
                        }
                    }
                }
                .disabled(builder.draft.name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
            }
        }
        .errorAlert(Binding(get: { builder.errorMessage }, set: { if $0 == nil { builder.clearError() } }))
    }
}
