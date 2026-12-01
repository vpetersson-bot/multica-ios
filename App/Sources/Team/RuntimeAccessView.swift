import MulticaKit
import SwiftUI

extension RuntimeAccessScope {
    var title: LocalizedStringKey {
        switch self {
        case .private: "Only Me"
        case .members: "Specific Members"
        case .public: "Workspace"
        }
    }

    var systemImage: String {
        switch self {
        case .private: "lock"
        case .members: "person.2"
        case .public: "globe"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .private: "Only the owner can bind agents to this runtime."
        case .members: "The owner and the chosen members can bind agents to this runtime."
        case .public: "Anyone in the workspace can bind agents to this runtime."
        }
    }
}

/// Who may bind agents to a runtime and who it's shared with. The owner edits
/// it; everyone else reads it.
struct RuntimeAccessSection: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var editing: Bool
    let store: RuntimeAccessStore

    var body: some View {
        let runtime = store.runtime
        let scope = store.scope
        let canShare = session.teamPermissions(directory).canShare(runtime)
        Section {
            if canShare {
                Button {
                    editing = true
                } label: {
                    LabeledContent("Access") {
                        HStack(spacing: 6) {
                            if store.isSaving { ProgressView() }
                            Label(scope.title, systemImage: scope.systemImage)
                        }
                    }
                }
                .foregroundStyle(.primary)
                .disabled(store.isSaving)
            } else {
                LabeledContent("Access") { Label(scope.title, systemImage: scope.systemImage) }
            }
            if scope == .members {
                ForEach(runtime.sharedWith, id: \.self) { userID in
                    let member = directory.member(userID: userID)
                    HStack {
                        Avatar(name: member?.name ?? "", path: member?.avatarURL, size: 24)
                        Text(member?.name ?? String(localized: "Former member"))
                    }
                }
            }
        } header: {
            Text("Sharing")
        } footer: {
            Text(scope.explanation)
        }
    }

    static func revocationMessage(_ plan: RuntimeAccessRevocationPlan) -> String {
        let names = plan.agents.map(\.name).formatted(.list(type: .and))
        var parts: [String] = []
        if !plan.agents.isEmpty {
            parts.append(String(localized: "Teammates' agents lose this runtime and need a new one before they can run: \(names)."))
        }
        if !plan.activeTaskIDs.isEmpty {
            parts.append(String(localized: "\(plan.activeTaskIDs.count) active runs will be cancelled, and their autopilots paused."))
        }
        return parts.joined(separator: " ")
    }
}

extension View {
    /// The access editor sheet and the revocation review, for a screen that shows `RuntimeAccessSection`.
    func runtimeAccessPresentations(_ store: RuntimeAccessStore, editing: Binding<Bool>) -> some View {
        modifier(RuntimeAccessPresentations(store: store, editing: editing))
    }
}

private struct RuntimeAccessPresentations: ViewModifier {
    let store: RuntimeAccessStore
    @Binding var editing: Bool
    /// The plan on screen. A plan that changed while the owner reviewed it is shown again.
    @State private var shownPlan: RuntimeAccessRevocationPlan?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $editing) { RuntimeAccessSheet(store: store) }
            .alert(
                store.planChanged ? "Access Changed While You Reviewed" : "Restrict Access?",
                isPresented: Binding(get: { shownPlan != nil }, set: { if !$0 { shownPlan = nil } }),
                presenting: shownPlan
            ) { _ in
                Button("Restrict Access", role: .destructive) { Task { await store.confirmRevocation() } }
                Button("Cancel", role: .cancel) { store.cancelRevocation() }
            } message: { plan in
                Text(RuntimeAccessSection.revocationMessage(plan))
            }
            .onChange(of: store.pendingRevocation) { _, plan in shownPlan = plan }
            .onChange(of: store.planChanged) { _, changed in if changed { shownPlan = store.pendingRevocation } }
            .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

/// Picks the scope and, for specific members, who. Nothing is shared until Save.
struct RuntimeAccessSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var scope: RuntimeAccessScope = .private
    @State private var memberIDs: Set<String> = []
    @State private var loaded = false
    let store: RuntimeAccessStore

    private var unchanged: Bool {
        scope == store.scope && (scope != .members || memberIDs == Set(store.runtime.sharedWith))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Access", selection: $scope) {
                        ForEach(RuntimeAccessScope.allCases, id: \.self) { scope in
                            Label(scope.title, systemImage: scope.systemImage).tag(scope)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } footer: {
                    Text(scope.explanation)
                }
                if scope == .members {
                    Section("Share With") {
                        let candidates = directory.members.filter { $0.userID != store.runtime.ownerID }
                        if candidates.isEmpty { Text("No other members in this workspace.").foregroundStyle(.secondary) }
                        ForEach(candidates) { member in
                            Button {
                                if memberIDs.contains(member.userID) {
                                    memberIDs.remove(member.userID)
                                } else {
                                    memberIDs.insert(member.userID)
                                }
                            } label: {
                                HStack {
                                    Avatar(name: member.name, path: member.avatarURL, size: 24)
                                    Text(member.name).foregroundStyle(.primary)
                                    Spacer()
                                    if memberIDs.contains(member.userID) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                            .accessibilityAddTraits(memberIDs.contains(member.userID) ? .isSelected : [])
                        }
                    }
                }
            }
            .desktopForm()
            .navigationTitle("Runtime Access")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let ids = Array(memberIDs).sorted()
                        let chosen = scope
                        dismiss()
                        Task { await store.setAccess(chosen, members: ids) }
                    }
                    .disabled(unchanged || (scope == .members && memberIDs.isEmpty))
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                scope = store.scope
                memberIDs = Set(store.runtime.sharedWith)
            }
        }
        .macSheetFrame()
    }
}
