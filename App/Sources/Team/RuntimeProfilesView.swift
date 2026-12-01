import MulticaKit
import SwiftUI

/// Custom runtimes: agent CLIs the workspace wraps under its own name, with
/// launch flags every agent on them inherits. Members read them; admins
/// create, edit and delete.
struct RuntimeProfilesView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var creating = false
    @State private var showBuiltins = false
    let profiles: RuntimeProfilesStore
    let runtimes: RuntimesStore

    var body: some View {
        let canManage = session.teamPermissions(directory).canManageRuntimeProfiles
        LoadingContent(state: profiles.state, retry: profiles.refresh) { _ in
            List {
                Section {
                    ForEach(profiles.profiles) { profile in
                        NavigationLink {
                            RuntimeProfileDetailView(profileID: profile.id, profiles: profiles, runtimes: runtimes)
                        } label: {
                            RuntimeProfileRow(profile: profile)
                        }
                    }
                } footer: {
                    Text(
                        "A custom runtime starts a compatible CLI with its own command and flags. The daemon on its machine registers it once the command is on that machine's PATH."
                    )
                }
                Section {
                    DisclosureGroup("Built-in Runtimes", isExpanded: $showBuiltins) {
                        ForEach(RuntimeProfile.runtimeTypes, id: \.self) { type in
                            Text(RuntimeProfile.runtimeTypeName(type))
                        }
                    }
                } footer: {
                    Text("Daemons detect these on their own. A custom runtime is based on one of them.")
                }
            }
            .overlay {
                if profiles.profiles.isEmpty {
                    ContentUnavailableView(
                        "No custom runtimes", systemImage: "terminal",
                        description: Text(
                            canManage
                                ? "Add one to run a wrapped or differently configured agent CLI."
                                : "Workspace admins can add custom runtimes."))
                }
            }
        }
        .navigationTitle("Custom Runtimes")
        .toolbar {
            if canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Custom Runtime", systemImage: "plus") { creating = true }
                }
            }
        }
        .sheet(isPresented: $creating) {
            RuntimeProfileFormView(store: profiles, editing: nil, machines: RuntimeMachine.machines(from: runtimes.runtimes))
        }
        .task { await profiles.refresh() }
        .refreshable { await profiles.refresh() }
        .onRealtimeEvent(session, perform: profiles.apply, onReconnect: profiles.refresh)
    }
}

struct RuntimeProfileRow: View {
    let profile: RuntimeProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(profile.displayName).foregroundStyle(profile.enabled ? .primary : .secondary)
                if !profile.enabled {
                    Text("Disabled").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
            }
            Text("\(RuntimeProfile.runtimeTypeName(profile.runtimeType)) · \(profile.commandName)")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// One custom runtime: what it runs, where, and the runtimes it registered.
struct RuntimeProfileDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var errorMessage: String?
    let profileID: String
    let profiles: RuntimeProfilesStore
    let runtimes: RuntimesStore

    var body: some View {
        Group {
            if let profile = profiles.profile(id: profileID) {
                content(profile)
            } else {
                ContentUnavailableView("Custom runtime deleted", systemImage: "terminal")
            }
        }
        .inlineNavigationTitle()
        .errorAlert($errorMessage)
    }

    private func content(_ profile: RuntimeProfile) -> some View {
        let instances = runtimes.runtimes.filter { $0.profileID == profile.id }
        let canManage = session.teamPermissions(directory).canManageRuntimeProfiles
        return List {
            RuntimeProfileFields(profile: profile, machines: RuntimeMachine.machines(from: runtimes.runtimes))
            Section {
                if instances.isEmpty {
                    Text("Not registered yet. Its daemon registers it once the command is on that machine's PATH.")
                        .foregroundStyle(.secondary)
                }
                ForEach(instances) { runtime in
                    NavigationLink {
                        RuntimeDetailView(runtime: runtime, list: runtimes, profiles: profiles)
                    } label: {
                        RuntimeRow(runtime: runtime)
                    }
                }
            } header: {
                Text("Runtimes")
            }
            if canManage {
                Section {
                    Button("Delete Custom Runtime", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Removes its runtime on every machine. Agents still on it must be moved or archived first.")
                }
            }
        }
        .groupedListStyle()
        .navigationTitle(profile.displayName)
        .toolbar {
            if canManage {
                ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
            }
        }
        .sheet(isPresented: $editing) {
            RuntimeProfileFormView(store: profiles, editing: profile, machines: RuntimeMachine.machines(from: runtimes.runtimes))
        }
        .confirmationDialog("Delete \(profile.displayName)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Custom Runtime", role: .destructive) {
                Task {
                    if await profiles.delete(profile) {
                        runtimes.removeRuntimes(ofProfile: profile.id)
                        dismiss()
                    } else {
                        errorMessage = profiles.takeError()
                    }
                }
            }
        } message: {
            Text("Its runtime is removed from every machine that registered it.")
        }
    }
}

/// A profile's settings as read-only rows.
struct RuntimeProfileFields: View {
    let profile: RuntimeProfile
    let machines: [RuntimeMachine]

    var body: some View {
        Section {
            LabeledContent("Based on", value: RuntimeProfile.runtimeTypeName(profile.runtimeType))
            LabeledContent("Machine", value: machineName)
            LabeledContent("Status", value: profile.enabled ? String(localized: "Enabled") : String(localized: "Disabled"))
            VStack(alignment: .leading, spacing: 4) {
                Text("Command").font(.caption).foregroundStyle(.secondary)
                Text(profile.commandLine).font(.callout.monospaced()).textSelection(.enabled)
            }
            if let description = profile.trimmedDescription {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Description").font(.caption).foregroundStyle(.secondary)
                    Text(description)
                }
            }
        } header: {
            Text("Custom Runtime")
        }
    }

    private var machineName: String {
        guard let daemonID = profile.daemonID else { return String(localized: "Not bound") }
        return machines.first { $0.daemonID == daemonID }?.title ?? String(localized: "Unknown machine")
    }
}

/// Creates or edits a custom runtime with the web form's fields: the built-in
/// runtime it is based on (fixed once created), its machine, name, command
/// line with fixed flags, and description.
struct RuntimeProfileFormView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = RuntimeProfileDraft()
    @State private var loaded = false
    @State private var showProblem = false
    @State private var errorMessage: String?
    let store: RuntimeProfilesStore
    let editing: RuntimeProfile?
    let machines: [RuntimeMachine]

    private var canChooseMachine: Bool { editing == nil || editing?.daemonID == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let editing {
                        LabeledContent("Based on", value: RuntimeProfile.runtimeTypeName(editing.runtimeType))
                    } else {
                        Picker("Based on", selection: $draft.runtimeType) {
                            ForEach(RuntimeProfile.runtimeTypes, id: \.self) { Text(RuntimeProfile.runtimeTypeName($0)).tag($0) }
                        }
                    }
                    if canChooseMachine {
                        Picker("Machine", selection: $draft.daemonID) {
                            Text("Choose…").tag(String?.none)
                            ForEach(machines) { machine in
                                Text(machine.isOnline ? machine.title : String(localized: "\(machine.title) · offline")).tag(
                                    Optional(machine.daemonID))
                            }
                        }
                    } else {
                        LabeledContent(
                            "Machine",
                            value: machines.first { $0.daemonID == editing?.daemonID }?.title ?? String(localized: "Unknown machine"))
                    }
                } footer: {
                    Text(
                        editing == nil
                            ? "Agents on it use the protocol of the runtime it's based on. This can't be changed later."
                            : "To use a different base runtime or machine, create a new custom runtime.")
                }
                Section {
                    TextField("Name", text: $draft.displayName)
                }
                Section {
                    TextField(
                        "claude --flag value", text: $draft.commandLine, prompt: desktopPrompt(Text("claude --flag value")), axis: .vertical
                    )
                    .promptField()
                    .font(.body.monospaced())
                    .textCapitalization(.never)
                    .autocorrectionDisabled()
                    .lineLimit(1...4)
                } header: {
                    Text("Command")
                } footer: {
                    if showProblem, case .failure(let error) = draft.parsedCommand {
                        Text(error.message).foregroundStyle(.red)
                    } else {
                        Text(
                            "The executable on the machine's PATH, then flags every agent on this runtime inherits. Per-agent flags stay on the agent."
                        )
                    }
                }
                Section("Description") {
                    TextField("What it's for", text: $draft.description, prompt: desktopPrompt(Text("What it's for")), axis: .vertical)
                        .lineLimit(2...5)
                        .promptField()
                }
            }
            .desktopForm()
            .navigationTitle(editing == nil ? "New Custom Runtime" : "Edit Custom Runtime")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if store.isSaving {
                        ProgressView()
                    } else {
                        Button(editing == nil ? "Create" : "Save") { save() }
                            .disabled(draft.trimmedName.isEmpty || draft.commandLine.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .errorAlert($errorMessage)
            .onAppear(perform: load)
        }
        .macSheetFrame()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let editing {
            draft = RuntimeProfileDraft(profile: editing)
        } else if machines.count == 1 {
            draft.daemonID = machines.first?.daemonID
        }
    }

    private func save() {
        showProblem = true
        if case .failure = draft.parsedCommand { return }
        Task {
            if await store.save(draft, editing: editing) != nil {
                dismiss()
            } else {
                errorMessage = store.takeError()
            }
        }
    }
}
