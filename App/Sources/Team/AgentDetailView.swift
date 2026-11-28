import Charts
import MulticaKit
import SwiftUI

/// An agent's page: profile and Message, then overview, activity,
/// instructions, skills, environment, custom arguments and runtime binding.
/// Editing follows the web rules: the owner and workspace admins only.
struct AgentDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: AgentDetailStore?
    @State private var chat: ChatSession?
    @State private var runTask: AgentTask?
    @State private var isStarting = false
    @State private var editingProfile = false
    @State private var confirmArchive = false
    @State private var confirmStopAll = false
    @State private var errorMessage: String?
    @State private var runtimes: [AgentRuntime] = []
    let agent: Agent

    var body: some View {
        Group {
            if let store {
                content(store, agent: store.agent.value ?? agent)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store?.agent.value?.name ?? agent.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $chat) { ChatConversationView(chat: $0) }
        .navigationDestination(item: $runTask) { RunTranscriptView(task: $0) }
        .errorAlert($errorMessage)
        .task {
            if store == nil { store = AgentDetailStore(api: session.api, agentID: agent.id, initial: agent) }
            await store?.refresh()
            if let list = try? await session.api.agentRuntimes() { runtimes = list }
        }
    }

    private func content(_ store: AgentDetailStore, agent: Agent) -> some View {
        let permissions = session.teamPermissions(directory)
        let canEdit = permissions.canEdit(agent)
        return List {
            header(agent, canInvoke: permissions.canInvoke(agent))
            if agent.isArchived {
                Section {
                    Label(
                        "This agent is archived. It can't be assigned work or chatted with until it's restored.", systemImage: "archivebox"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    if canEdit {
                        Button("Restore Agent", systemImage: "arrow.uturn.backward") { Task { await store.restore() } }
                    }
                }
            }
            overview(agent)
            activity(store)
            instructions(store, agent: agent, canEdit: canEdit)
            AgentSkillsSection(store: store, agent: agent, canEdit: canEdit)
            configuration(store, agent: agent, canEdit: canEdit)
            if canEdit && !agent.isArchived {
                Section {
                    Button("Archive Agent", systemImage: "archivebox", role: .destructive) { confirmArchive = true }
                } footer: {
                    Text("Archiving keeps the agent's history. Its open work stays where it is.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit", systemImage: "pencil") { editingProfile = true }
                        .accessibilityIdentifier("agent-edit")
                }
            }
        }
        .sheet(isPresented: $editingProfile) { AgentProfileForm(store: store, agent: agent) }
        .confirmationDialog("Archive \(agent.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive", role: .destructive) { Task { await store.archive() } }
        }
        .confirmationDialog("Stop all of \(agent.name)'s runs?", isPresented: $confirmStopAll, titleVisibility: .visible) {
            Button("Stop All Runs", role: .destructive) { Task { await store.cancelAllTasks() } }
        }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func header(_ agent: Agent, canInvoke: Bool) -> some View {
        Section {
            VStack(spacing: 10) {
                Avatar(name: agent.name, path: agent.avatarURL, isAgent: true, size: 72)
                Text(agent.name).font(.title2.bold())
                HStack(spacing: 6) {
                    if agent.isRuntimeBound {
                        AvailabilityDot(availability: agent.runtimeAvailability)
                        Text((agent.runtimeAvailability ?? agent.status.rawValue).capitalized)
                    } else {
                        Image(systemName: "bolt.horizontal.circle").foregroundStyle(.orange)
                        Text("No runtime")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if canInvoke {
                    Button {
                        startChat(agent)
                    } label: {
                        if isStarting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Label("Message", systemImage: "bubble.left.fill").frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isStarting || agent.isArchived || !agent.isRuntimeBound)
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func overview(_ agent: Agent) -> some View {
        if !agent.description.isEmpty {
            Section("About") { Text(agent.description) }
        }
        Section("Overview") {
            if let ownerID = agent.ownerID, let owner = directory.member(userID: ownerID) {
                LabeledContent("Owner") {
                    HStack(spacing: 6) {
                        Avatar(name: owner.name, path: owner.avatarURL, size: 20)
                        Text(owner.name)
                    }
                }
            }
            LabeledContent("Access", value: TeamFormat.accessTitle(AgentAccess(agent: agent)))
            if !agent.model.isEmpty { LabeledContent("Model", value: agent.model) }
            if !agent.thinkingLevel.isEmpty { LabeledContent("Reasoning", value: agent.thinkingLevel.capitalized) }
            if let limit = agent.maxConcurrentTasks { LabeledContent("Concurrent runs", value: "\(limit)") }
            if let created = agent.createdAt {
                LabeledContent("Created", value: created.formatted(date: .abbreviated, time: .omitted))
            }
        }
    }

    @ViewBuilder
    private func activity(_ store: AgentDetailStore) -> some View {
        let totals = store.activityTotals
        Section {
            if totals.runs > 0 {
                Chart(store.activity, id: \.bucketAt) { bucket in
                    BarMark(x: .value("Day", bucket.bucketAt, unit: .day), y: .value("Completed", bucket.completedCount))
                        .foregroundStyle(by: .value("Outcome", String(localized: "Completed")))
                    BarMark(x: .value("Day", bucket.bucketAt, unit: .day), y: .value("Failed", bucket.failedCount))
                        .foregroundStyle(by: .value("Outcome", String(localized: "Failed")))
                }
                .chartForegroundStyleScale([String(localized: "Completed"): Color.green, String(localized: "Failed"): Color.red])
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.month().day()) } }
                .frame(height: 140)
                LabeledContent("Runs", value: "\(totals.runs)")
                if totals.runs > 0 {
                    LabeledContent("Success rate", value: TeamFormat.percent(Double(totals.completed) / Double(totals.runs)))
                }
            } else {
                Text("No finished runs in the last 30 days.").foregroundStyle(.secondary)
            }
            ForEach(store.tasks.prefix(8)) { task in
                Button {
                    runTask = task
                } label: {
                    AgentTaskRow(task: task)
                }
                .disabled(!task.status.hasTranscript)
            }
            if !store.activeTasks.isEmpty && session.teamPermissions(directory).canEdit(store.agent.value ?? agent) {
                Button("Stop All Runs", systemImage: "stop.circle", role: .destructive) { confirmStopAll = true }
            }
        } header: {
            Text("Activity")
        } footer: {
            Text("Last 30 days")
        }
    }

    private func instructions(_ store: AgentDetailStore, agent: Agent, canEdit: Bool) -> some View {
        Section("Instructions") {
            if agent.instructions.isEmpty {
                Text("No instructions yet.").foregroundStyle(.secondary)
            } else {
                Text(agent.instructions)
                    .font(.callout)
                    .lineLimit(8)
                    .textSelection(.enabled)
            }
            if canEdit {
                NavigationLink("Edit Instructions") {
                    LongTextEditor(
                        title: String(localized: "Instructions"), text: agent.instructions,
                        footer: String(localized: "Sent to the agent at the start of every run.")
                    ) { text in
                        await store.update(UpdateAgentRequest(instructions: text))
                    }
                }
            }
        }
    }

    private func configuration(_ store: AgentDetailStore, agent: Agent, canEdit: Bool) -> some View {
        Section {
            NavigationLink {
                AgentRuntimePicker(store: store, agent: agent, canEdit: canEdit)
            } label: {
                LabeledContent("Runtime") {
                    Text(runtimeName(agent)).foregroundStyle(agent.isRuntimeBound ? Color.secondary : Color.orange)
                }
            }
            if canEdit {
                NavigationLink {
                    AgentEnvEditor(store: store)
                } label: {
                    LabeledContent(
                        "Environment", value: agent.customEnvKeyCount == 1 ? "1 variable" : "\(agent.customEnvKeyCount) variables")
                }
                NavigationLink {
                    LongTextEditor(
                        title: String(localized: "Custom Arguments"), text: agent.customArgs.joined(separator: "\n"),
                        footer: String(localized: "One argument per line, passed to the agent's CLI on every run.")
                    ) { text in
                        await store.update(UpdateAgentRequest(customArgs: CustomArgs.parse(text)))
                    }
                } label: {
                    LabeledContent("Custom arguments", value: "\(agent.customArgs.count)")
                }
            } else {
                LabeledContent("Environment", value: agent.hasCustomEnv ? String(localized: "Configured") : String(localized: "None"))
            }
        } header: {
            Text("Configuration")
        }
    }

    private func runtimeName(_ agent: Agent) -> String {
        guard agent.isRuntimeBound else { return String(localized: "Not bound") }
        // A runtime the person can't see stays unnamed; the server only shares its liveness.
        return runtimes.first { $0.id == agent.runtimeID }?.displayName ?? String(localized: "Bound")
    }

    private func startChat(_ agent: Agent) {
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                chat = try await session.chats.startSession(agentID: agent.id)
            } catch {
                errorMessage = error.userMessage
            }
        }
    }
}

/// One run in an agent's activity.
struct AgentTaskRow: View {
    let task: AgentTask

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1).foregroundStyle(.primary)
                if let date = task.createdAt {
                    Text(date.relative).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            TaskStatusLabel(task: task)
        }
    }

    private var title: String {
        if let summary = task.triggerSummary, !summary.isEmpty { return summary }
        if task.chatSessionID?.isEmpty == false { return String(localized: "Chat") }
        if task.autopilotRunID?.isEmpty == false { return String(localized: "Autopilot run") }
        return String(localized: "Issue run")
    }
}

/// Assigned skills with on/off switches, and the picker to change them.
struct AgentSkillsSection: View {
    @Environment(WorkspaceSession.self) private var session
    let store: AgentDetailStore
    let agent: Agent
    let canEdit: Bool

    var body: some View {
        Section {
            if agent.skills.isEmpty {
                Text("No skills assigned.").foregroundStyle(.secondary)
            }
            ForEach(agent.skills) { skill in
                if canEdit {
                    Toggle(isOn: Binding(get: { skill.enabled }, set: { value in Task { await store.setSkill(skill.id, enabled: value) } }))
                    {
                        skillLabel(skill)
                    }
                } else {
                    skillLabel(skill)
                }
            }
            if canEdit {
                NavigationLink("Choose Skills") {
                    SkillPicker(selected: Set(agent.skills.map(\.id))) { ids in
                        await store.setSkills(ids)
                    }
                }
            }
        } header: {
            Text("Skills")
        } footer: {
            if canEdit && !agent.skills.isEmpty { Text("Turned-off skills stay assigned but aren't given to the agent.") }
        }
    }

    private func skillLabel(_ skill: AgentSkillSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(skill.name)
            if !skill.description.isEmpty {
                Text(skill.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

/// Multi-select of workspace skills.
struct SkillPicker: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var store: SkillsStore?
    @State private var selected: Set<String>
    @State private var query = ""
    let onSave: ([String]) async -> Void

    init(selected: Set<String>, onSave: @escaping ([String]) async -> Void) {
        _selected = State(initialValue: selected)
        self.onSave = onSave
    }

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.state, retry: store.refresh) { _ in
                    List(store.skills(matching: query)) { skill in
                        Button {
                            if selected.contains(skill.id) { selected.remove(skill.id) } else { selected.insert(skill.id) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(skill.name).foregroundStyle(.primary)
                                    if !skill.description.isEmpty {
                                        Text(skill.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                if selected.contains(skill.id) {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    .overlay {
                        if store.skills().isEmpty {
                            ContentUnavailableView(
                                "No skills", systemImage: "book.closed", description: Text("Create or import skills in Team › Skills."))
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .searchable(text: $query)
        .navigationTitle("Skills")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        await onSave(Array(selected).sorted())
                        dismiss()
                    }
                }
            }
        }
        .task {
            if store == nil { store = SkillsStore(api: session.api) }
            await store?.refresh()
        }
    }
}

/// The runtime an agent runs on. Only runtimes the person may bind are offered.
struct AgentRuntimePicker: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var runtimes: RuntimesStore?
    let store: AgentDetailStore
    let agent: Agent
    let canEdit: Bool

    var body: some View {
        Group {
            if let runtimes {
                LoadingContent(state: runtimes.state, retry: runtimes.refresh) { _ in
                    let permissions = session.teamPermissions(directory)
                    List {
                        if !agent.isRuntimeBound {
                            Section {
                                Label("This agent lost its runtime. Pick one so it can run again.", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                            }
                        }
                        Section {
                            ForEach(runtimes.runtimes) { runtime in
                                let allowed = canEdit && permissions.canBind(to: runtime)
                                Button {
                                    Task {
                                        if await store.update(UpdateAgentRequest(runtimeID: runtime.id)) { dismiss() }
                                    }
                                } label: {
                                    HStack {
                                        RuntimeRow(runtime: runtime)
                                        if runtime.id == agent.runtimeID {
                                            Image(systemName: "checkmark").foregroundStyle(.tint)
                                        }
                                    }
                                }
                                .disabled(!allowed || runtime.id == agent.runtimeID)
                            }
                        } footer: {
                            Text("You can bind agents to your own runtimes, public ones, and runtimes shared with you.")
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Runtime")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if runtimes == nil { runtimes = RuntimesStore(api: session.api) }
            await runtimes?.refresh()
        }
    }
}

/// The env editor. Values stay hidden until revealed, which the server audits.
struct AgentEnvEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [EnvEntry] = []
    @State private var loaded = false
    let store: AgentDetailStore

    var body: some View {
        Form {
            if store.env == nil {
                Section {
                    Button("Reveal Variables", systemImage: "eye") {
                        Task {
                            await store.revealEnv()
                            if let env = store.env {
                                entries = EnvEntry.entries(from: env)
                                loaded = true
                            }
                        }
                    }
                } footer: {
                    Text("Values are secrets. Revealing them is recorded in the workspace's activity log.")
                }
            } else {
                Section {
                    ForEach($entries) { $entry in
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("NAME", text: $entry.key)
                                .font(.body.monospaced())
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                            SecureField("Value", text: $entry.value)
                                .font(.callout.monospaced())
                            if !entry.key.isEmpty && !EnvEntry.isValidKey(entry.key.trimmingCharacters(in: .whitespaces)) {
                                Text("Use letters, digits and underscores, not starting with a digit.")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    .onDelete { entries.remove(atOffsets: $0) }
                    Button("Add Variable", systemImage: "plus") { entries.append(EnvEntry(key: "", value: "")) }
                } footer: {
                    Text("Passed to the agent's process on every run.")
                }
            }
        }
        .navigationTitle("Environment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.env != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { if await store.saveEnv(EnvEntry.map(from: entries)) { dismiss() } }
                    }
                    .disabled(!isValid || store.isSaving)
                }
            }
        }
        .onAppear {
            if let env = store.env, !loaded {
                entries = EnvEntry.entries(from: env)
                loaded = true
            }
        }
    }

    private var isValid: Bool {
        entries.allSatisfy { entry in
            let key = entry.key.trimmingCharacters(in: .whitespaces)
            return key.isEmpty || EnvEntry.isValidKey(key)
        }
    }
}

/// Name, description, access, model and concurrency.
struct AgentProfileForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(WorkspaceSession.self) private var session
    @State private var name: String
    @State private var description: String
    @State private var access: AgentAccess
    @State private var memberIDs: Set<String>
    @State private var model: String
    @State private var maxConcurrent: Int
    let store: AgentDetailStore
    let agent: Agent

    init(store: AgentDetailStore, agent: Agent) {
        self.store = store
        self.agent = agent
        _name = State(initialValue: agent.name)
        _description = State(initialValue: agent.description)
        _access = State(initialValue: AgentAccess(agent: agent))
        _memberIDs = State(initialValue: Set(agent.invocationTargets.filter { $0.targetType == "member" }.compactMap(\.targetID)))
        _model = State(initialValue: agent.model)
        _maxConcurrent = State(initialValue: agent.maxConcurrentTasks ?? 1)
    }

    /// Only the owner may change who can invoke the agent; the server ignores it from admins.
    private var canChangeAccess: Bool { agent.ownerID == session.user.id }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section {
                    AgentAccessPicker(access: $access, memberIDs: $memberIDs)
                        .disabled(!canChangeAccess)
                } header: {
                    Text("Who can use it")
                } footer: {
                    if !canChangeAccess { Text("Only the agent's owner can change who can use it.") }
                }
                Section("Run") {
                    TextField("Model (runtime default)", text: $model)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Stepper("Concurrent runs: \(maxConcurrent)", value: $maxConcurrent, in: 1...20)
                }
            }
            .navigationTitle("Edit Agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || store.isSaving)
                }
            }
        }
    }

    private func save() {
        var request = UpdateAgentRequest()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName != agent.name { request.name = trimmedName }
        if description != agent.description { request.description = description }
        if model != agent.model { request.model = model.trimmingCharacters(in: .whitespaces) }
        if maxConcurrent != agent.maxConcurrentTasks { request.maxConcurrentTasks = maxConcurrent }
        if canChangeAccess {
            let (mode, targets) = access.wire(memberIDs: Array(memberIDs).sorted())
            if mode != agent.permissionMode || Set(targets.map(\.targetID)) != Set(agent.invocationTargets.map(\.targetID)) {
                request.permissionMode = mode
                request.invocationTargets = targets
            }
        }
        guard request != UpdateAgentRequest() else {
            dismiss()
            return
        }
        Task { if await store.update(request) { dismiss() } }
    }
}

/// Private / workspace / specific members, with the member list for the last.
struct AgentAccessPicker: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(WorkspaceSession.self) private var session
    @Binding var access: AgentAccess
    @Binding var memberIDs: Set<String>

    var body: some View {
        Picker("Access", selection: $access) {
            ForEach(AgentAccess.allCases, id: \.self) { Text(TeamFormat.accessTitle($0)).tag($0) }
        }
        if access == .members {
            ForEach(directory.members.filter { $0.userID != session.user.id && $0.role != .guest }) { member in
                Button {
                    if memberIDs.contains(member.userID) { memberIDs.remove(member.userID) } else { memberIDs.insert(member.userID) }
                } label: {
                    HStack {
                        Avatar(name: member.name, path: member.avatarURL, size: 24)
                        Text(member.name).foregroundStyle(.primary)
                        Spacer()
                        if memberIDs.contains(member.userID) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                }
            }
        }
    }
}
