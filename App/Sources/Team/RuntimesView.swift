import Charts
import MulticaKit
import SwiftUI

/// The workspace's runtimes: one agent CLI on one machine, or in the cloud.
struct RuntimesView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: RuntimesStore?
    @State private var profiles: RuntimeProfilesStore?

    var body: some View {
        Group {
            if let store, let profiles {
                content(store, profiles: profiles)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Runtimes")
        .task {
            let store = self.store ?? RuntimesStore(api: session.api)
            let profiles = self.profiles ?? RuntimeProfilesStore(api: session.api, workspaceID: session.workspace.id)
            self.store = store
            self.profiles = profiles
            async let runtimes: Void = store.refresh()
            async let custom: Void = profiles.refresh()
            _ = await (runtimes, custom)
        }
    }

    private func content(_ store: RuntimesStore, profiles: RuntimeProfilesStore) -> some View {
        let permissions = session.teamPermissions(directory)
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            let runtimes = store.runtimes
            List {
                Section {
                    NavigationLink {
                        RuntimeProfilesView(profiles: profiles, runtimes: store)
                    } label: {
                        LabeledContent {
                            if let count = profiles.state.value?.count, count > 0 { Text("\(count)") }
                        } label: {
                            Label("Custom Runtimes", systemImage: "terminal")
                        }
                    }
                }
                ForEach(runtimes) { runtime in
                    NavigationLink {
                        RuntimeDetailView(runtime: runtime, list: store, profiles: profiles)
                    } label: {
                        RuntimeRow(runtime: runtime)
                    }
                    .swipeActions {
                        // A custom runtime goes with its profile, deleted from its own screen.
                        if permissions.canDelete(runtime) && !runtime.isOnline && !runtime.isCustom {
                            Button("Delete", systemImage: "trash", role: .destructive) { Task { _ = await store.delete(runtime) } }
                        }
                    }
                }
            }
            .overlay {
                if runtimes.isEmpty {
                    ContentUnavailableView(
                        "No runtimes", systemImage: "desktopcomputer",
                        description: Text("Run the Multica daemon on a machine with an agent CLI installed to register a runtime."))
                }
            }
        }
        .refreshable {
            async let runtimes: Void = store.refresh()
            async let custom: Void = profiles.refresh()
            _ = await (runtimes, custom)
        }
        .onRealtimeEvent(
            session,
            perform: { event in
                await store.apply(event)
                await profiles.apply(event)
            },
            onReconnect: {
                await store.refresh()
                await profiles.refresh()
            }
        )
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

struct RuntimeRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let runtime: AgentRuntime

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: runtime.isCloud ? "cloud" : "desktopcomputer")
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(runtime.displayName).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            let scope = RuntimeAccessScope(runtime)
            Image(systemName: scope.systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(scope.title))
            RuntimeStatusDot(isOnline: runtime.isOnline)
        }
    }

    private var subtitle: String {
        var parts = [runtime.isCustom ? String(localized: "Custom") : "", runtime.provider.capitalized]
        if let ownerID = runtime.ownerID, let owner = directory.member(userID: ownerID) { parts.append(owner.name) }
        if !runtime.isOnline, let seen = runtime.lastSeenAt { parts.append(String(localized: "seen \(seen.relative)")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// One runtime: details, usage charts over a window, cost by agent and by
/// hour, and the skills found on its machine, which can be imported.
struct RuntimeDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var store: RuntimeDetailStore?
    @State private var conflict: (skill: RuntimeLocalSkill, targetID: String)?
    @State private var confirmDelete = false
    @State private var access: RuntimeAccessStore?
    @State private var editingAccess = false
    @State private var editingProfile = false
    @State private var confirmDeleteProfile = false
    @State private var profileError: String?
    /// The runtime as it was opened; `current` follows the list's refreshes.
    let runtime: AgentRuntime
    let list: RuntimesStore
    let profiles: RuntimeProfilesStore

    private var current: AgentRuntime { list.runtime(id: runtime.id) ?? runtime }

    var body: some View {
        Group {
            if let store, let access {
                content(store, access: access)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(current.displayName)
        .inlineNavigationTitle()
        .task {
            if store == nil { store = RuntimeDetailStore(api: session.api, runtime: runtime) }
            if access == nil {
                access = RuntimeAccessStore(api: session.api, runtime: current) { [list] updated in list.replace(updated) }
            }
            await store?.refreshUsage()
        }
        .onChange(of: current) { _, updated in access?.sync(updated) }
        .onRealtimeEvent(
            session,
            perform: { event in
                await list.apply(event)
                await profiles.apply(event)
            })
    }

    private func content(_ store: RuntimeDetailStore, access: RuntimeAccessStore) -> some View {
        let runtime = current
        let permissions = session.teamPermissions(directory)
        let profile = profiles.profile(id: runtime.profileID)
        let agents = directory.agents.filter { $0.runtimeID == runtime.id && !$0.isArchived }
        return List {
            Section {
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        RuntimeStatusDot(isOnline: runtime.isOnline)
                        Text(runtime.isOnline ? "Online" : "Offline")
                    }
                }
                LabeledContent("Provider", value: runtime.provider.capitalized)
                LabeledContent("Mode", value: runtime.isCloud ? String(localized: "Cloud") : String(localized: "Local"))
                if !runtime.deviceInfo.isEmpty { LabeledContent("Device", value: runtime.deviceInfo) }
                if let version = runtime.cliVersion { LabeledContent("Daemon", value: version) }
                if let ownerID = runtime.ownerID, let owner = directory.member(userID: ownerID) {
                    LabeledContent("Owner", value: owner.name)
                }
                if let limit = runtime.maxConcurrentTasks { LabeledContent("Concurrent runs", value: "\(limit)") }
                if let seen = runtime.lastSeenAt { LabeledContent("Last seen", value: seen.relative) }
            }
            RuntimeAccessSection(editing: $editingAccess, store: access)
            if let profile {
                RuntimeProfileFields(profile: profile, machines: RuntimeMachine.machines(from: list.runtimes))
                if permissions.canManageRuntimeProfiles {
                    Section {
                        Button("Edit Custom Runtime", systemImage: "pencil") { editingProfile = true }
                        Button("Delete Custom Runtime", systemImage: "trash", role: .destructive) { confirmDeleteProfile = true }
                    } footer: {
                        Text("Changes apply to this custom runtime on every machine that registered it.")
                    }
                }
            }
            usage(store)
            if !agents.isEmpty {
                Section("Agents (\(agents.count))") {
                    ForEach(agents) { agent in
                        NavigationLink {
                            AgentDetailView(agent: agent)
                        } label: {
                            AgentRow(agent: agent)
                        }
                    }
                }
            }
            localSkills(store)
            if permissions.canDelete(runtime) && !runtime.isOnline && !runtime.isCustom {
                Section {
                    Button("Delete Runtime", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Agents on this runtime keep their configuration and need a new runtime before they can run.")
                }
            }
        }
        .groupedListStyle()
        .runtimeAccessPresentations(access, editing: $editingAccess)
        .confirmationDialog("Delete \(runtime.displayName)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Runtime", role: .destructive) { Task { if await list.delete(runtime) { dismiss() } } }
        }
        .sheet(isPresented: $editingProfile) {
            if let profile {
                RuntimeProfileFormView(store: profiles, editing: profile, machines: RuntimeMachine.machines(from: list.runtimes))
            }
        }
        .confirmationDialog(
            "Delete \(profile?.displayName ?? runtime.displayName)?", isPresented: $confirmDeleteProfile, titleVisibility: .visible
        ) {
            Button("Delete Custom Runtime", role: .destructive) {
                guard let profile else { return }
                Task {
                    if await profiles.delete(profile) {
                        list.removeRuntimes(ofProfile: profile.id)
                        dismiss()
                    } else {
                        profileError = profiles.takeError()
                    }
                }
            }
        } message: {
            Text("Its runtime is removed from every machine that registered it.")
        }
        .errorAlert($profileError)
        .alert(
            "A skill with this name exists",
            isPresented: Binding(get: { conflict != nil }, set: { if !$0 { conflict = nil } })
        ) {
            Button("Replace") {
                if let conflict { Task { await store.importSkill(conflict.skill, overwrite: conflict.targetID) } }
                conflict = nil
            }
            Button("Cancel", role: .cancel) { conflict = nil }
        } message: {
            Text("Replace the workspace skill with the one from this machine?")
        }
        .alert(store.notice ?? "", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.clearNotice() } })) {
            Button("OK", role: .cancel) {}
        }
        .refreshable { await store.refreshUsage() }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    @ViewBuilder
    private func usage(_ store: RuntimeDetailStore) -> some View {
        Section {
            Picker("Window", selection: Binding(get: { store.window }, set: { value in Task { await store.setWindow(value) } })) {
                ForEach(UsageWindow.allCases, id: \.self) { Text(TeamFormat.windowTitle($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            let total = store.total
            HStack {
                UsageTile(title: "Cost", value: TeamFormat.cost(total.cost))
                UsageTile(title: "Tokens", value: TeamFormat.tokens(total.tokens))
                UsageTile(title: "Runs", value: "\(total.tasks)")
            }
            if total.tokens > 0 {
                DailyCostChart(points: store.dailyPoints)
                    .frame(height: 160)
            } else if !store.isLoadingUsage {
                Text("No usage in this window.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Usage")
        } footer: {
            Text("Cost is what the provider charged, plus an estimate at list prices for usage it didn't price.")
        }
        let byAgent = UsageSummary.byAgent(store.byAgent)
        if !byAgent.isEmpty {
            Section("Cost by Agent") {
                ForEach(byAgent) { point in
                    LabeledContent(directory.agent(id: point.key)?.name ?? String(localized: "Unknown agent")) {
                        VStack(alignment: .trailing) {
                            Text(TeamFormat.cost(point.cost))
                            Text("\(TeamFormat.tokens(point.tokens)) tokens").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        let hours = UsageSummary.byHour(store.byHour)
        if hours.contains(where: { $0.tokens > 0 }) {
            Section("By Hour") {
                Chart(hours) { point in
                    BarMark(x: .value("Hour", Int(point.key) ?? 0), y: .value("Tokens", point.tokens))
                }
                .chartXScale(domain: 0...23)
                .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) }
                .frame(height: 120)
            }
        }
    }

    @ViewBuilder
    private func localSkills(_ store: RuntimeDetailStore) -> some View {
        Section {
            switch store.localSkills {
            case .idle:
                Button("Find Skills on This Machine", systemImage: "magnifyingglass") { Task { await store.loadLocalSkills() } }
                    .disabled(!runtime.isOnline)
            case .loading:
                HStack {
                    ProgressView()
                    Text("Asking the runtime…").foregroundStyle(.secondary)
                }
            case .unsupported:
                Text("This runtime's daemon is too old to list local skills.").foregroundStyle(.secondary)
            case .failed(let message):
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { Task { await store.loadLocalSkills() } }
            case .loaded(let skills):
                if skills.isEmpty { Text("No skills found on this machine.").foregroundStyle(.secondary) }
                ForEach(skills) { skill in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(skill.name)
                            Text(skill.sourcePath).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if store.importing.contains(skill.key) {
                            ProgressView()
                        } else if session.teamPermissions(directory).canCreate {
                            Button("Import") {
                                Task {
                                    let result = await store.importSkill(skill)
                                    if result?.status == .conflict, let existing = result?.conflict, existing.canOverwrite {
                                        conflict = (skill, existing.existingSkillID)
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        } header: {
            Text("Local Skills")
        } footer: {
            Text("Skills installed for this runtime's CLI on its machine. Import one to share it with the workspace.")
        }
    }
}

/// A headline figure in a dashboard row.
struct UsageTile: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Cost per day as bars.
struct DailyCostChart: View {
    let points: [UsagePoint]

    var body: some View {
        Chart(points) { point in
            BarMark(x: .value("Day", TeamFormat.day(point.key), unit: .day), y: .value("Cost", point.cost))
                .foregroundStyle(Color.accentColor.gradient)
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) { Text(TeamFormat.cost(amount)) }
                }
            }
        }
        .accessibilityLabel(Text("Daily cost"))
    }
}
