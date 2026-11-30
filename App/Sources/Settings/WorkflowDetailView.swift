import MulticaKit
import SwiftUI

/// One workflow: its name and its steps, each with who picks the issue up
/// there and where it goes next. Adding or removing columns is done on the web.
struct WorkflowDetailView: View {
    let workflowID: String
    let store: SettingsListStore<IssueWorkflow>
    let statuses: StatusCatalogStore

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var name = ""
    @State private var description = ""
    @State private var confirmDelete = false

    private var workflow: IssueWorkflow? { store.items.first { $0.id == workflowID } }
    private var canEdit: Bool { workflow?.canEdit(userID: session.user.id, role: session.role) ?? false }

    var body: some View {
        if let workflow {
            Form {
                if !canEdit {
                    ReadOnlyNotice(
                        text: workflow.isDefault
                            ? "Only owners and admins can change the default workflow."
                            : "Only its owner and admins can change this workflow.")
                }
                Section {
                    if workflow.isDefault {
                        LabeledContent("Name", value: workflow.name)
                    } else {
                        TextField("Name", text: $name).disabled(!canEdit)
                    }
                    TextField("Description", text: $description, axis: .vertical).lineLimit(1...4).disabled(!canEdit)
                }

                Section {
                    ForEach(workflow.steps) { step in
                        NavigationLink {
                            HandoffEditorView(workflow: workflow, step: step, store: store, canEdit: canEdit && step.acceptsHandoff)
                        } label: {
                            StepRow(step: step, status: directory.statusDefinition(for: step.statusKey))
                        }
                    }
                } header: {
                    Text("Steps")
                } footer: {
                    Text("Change which columns this workflow has on the web.")
                }

                if !workflow.isDefault {
                    Section {
                        LabeledContent("Projects using it", value: "\(workflow.projectIDs.count)")
                    }
                }

                Section {
                    OpenOnWebRow(url: session.webSettingsURL(.workflows), title: "Edit Columns on the Web")
                    if canEdit, !workflow.isDefault {
                        Button("Delete Workflow", role: .destructive) { confirmDelete = true }
                            .disabled(!workflow.projectIDs.isEmpty)
                    }
                } footer: {
                    if canEdit, !workflow.isDefault, !workflow.projectIDs.isEmpty {
                        Text("Move its projects to another workflow before deleting it.")
                    }
                }
            }
            .desktopForm()
            .navigationTitle(workflow.name)
            .toolbar {
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { await save(workflow) } }.disabled(!hasChanges(workflow) || !isValid(workflow))
                    }
                }
            }
            .onAppear {
                name = workflow.name
                description = workflow.description
            }
            .confirmationDialog("Delete \(workflow.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Workflow", role: .destructive) {
                    let api = session.api
                    Task {
                        if await store.remove(workflow.id, { try await api.deleteIssueWorkflow(id: workflow.id) }) { dismiss() }
                    }
                }
            }
            .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
        } else {
            ContentUnavailableView("Workflow not found", systemImage: "arrow.triangle.branch")
        }
    }

    private func hasChanges(_ workflow: IssueWorkflow) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines) != workflow.name || description != workflow.description
    }

    private func isValid(_ workflow: IssueWorkflow) -> Bool {
        let others = store.items.filter { $0.id != workflow.id }
        let nameOK = workflow.isDefault || IssueWorkflow.validateName(name, others: others) != nil
        return nameOK && description.count <= IssueWorkflow.descriptionLimit
    }

    private func save(_ workflow: IssueWorkflow) async {
        let api = session.api
        let body = IssueWorkflowWriteRequest(
            name: workflow.isDefault ? nil : name.trimmingCharacters(in: .whitespacesAndNewlines), description: description)
        await store.upsert { try await api.updateIssueWorkflow(id: workflow.id, body) }
    }
}

private struct StepRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let step: WorkflowStep
    let status: IssueStatusDefinition

    var body: some View {
        HStack(spacing: 10) {
            StatusIcon(definition: status)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.name)
                Text(HandlerText.describe(step.handler, directory: directory)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
enum HandlerText {
    static func describe(_ handler: WorkflowHandler, directory: WorkspaceDirectory) -> String {
        switch handler.type {
        case .none: String(localized: "No hand-off")
        case .projectLead: String(localized: "Project lead")
        case .creator: String(localized: "Issue creator")
        case .agent: directory.name(of: .agent, id: handler.id)
        case .squad: directory.name(of: .squad, id: handler.id)
        case .member: directory.name(of: .member, id: handler.id)
        default: handler.type.rawValue
        }
    }

    static func title(_ type: WorkflowHandlerType) -> LocalizedStringKey {
        switch type {
        case .none: "Nobody"
        case .agent: "Agent"
        case .squad: "Squad"
        case .member: "Person"
        case .projectLead: "Project lead"
        case .creator: "Issue creator"
        default: LocalizedStringKey(type.rawValue)
        }
    }
}

/// Who picks an issue up when it enters this step, what they're told, and
/// where it goes on success or when sent back.
private struct HandoffEditorView: View {
    let workflow: IssueWorkflow
    let step: WorkflowStep
    let store: SettingsListStore<IssueWorkflow>
    let canEdit: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var type: WorkflowHandlerType = .none
    @State private var handlerID = ""
    @State private var instructions = ""
    @State private var next: IssueStatus?
    @State private var back: IssueStatus?

    private var otherSteps: [WorkflowStep] { workflow.steps.filter { $0.statusKey != step.statusKey } }

    private struct Candidate: Identifiable {
        let id: String
        let name: String
    }

    private var candidates: [Candidate] {
        switch type {
        case .agent: directory.agents.filter { !$0.isArchived }.map { Candidate(id: $0.id, name: $0.name) }
        case .squad: directory.squads.map { Candidate(id: $0.id, name: $0.name) }
        case .member: directory.members.filter { $0.role != .guest }.map { Candidate(id: $0.userID, name: $0.name) }
        default: []
        }
    }

    private var isValid: Bool {
        (!type.needsID || !handlerID.isEmpty) && instructions.count <= IssueWorkflow.instructionsLimit
    }

    var body: some View {
        Form {
            if !step.acceptsHandoff {
                Section {
                    Text("Issues in this column don't hand off to anyone.").foregroundStyle(.secondary)
                }
            } else {
                Section("Picked Up By") {
                    Picker("Handler", selection: $type) {
                        ForEach(WorkflowHandlerType.handoffChoices, id: \.self) { choice in
                            Text(HandlerText.title(choice)).tag(choice)
                        }
                    }
                    if type.needsID {
                        Picker(HandlerText.title(type), selection: $handlerID) {
                            Text("Choose…").tag("")
                            ForEach(candidates) { candidate in
                                Text(candidate.name).tag(candidate.id)
                            }
                        }
                    }
                }
                Section {
                    TextField(
                        "What to do at this step", text: $instructions, prompt: desktopPrompt(Text("What to do at this step")),
                        axis: .vertical
                    ).lineLimit(3...12)
                        .promptField()
                } header: {
                    Text("Instructions")
                } footer: {
                    Text("\(instructions.count)/\(IssueWorkflow.instructionsLimit)")
                }
                Section("Then") {
                    statusPicker("When done, move to", selection: $next)
                    statusPicker("When sent back, move to", selection: $back)
                }
            }
        }
        .desktopForm()
        .disabled(!canEdit)
        .navigationTitle(directory.statusDefinition(for: step.statusKey).name)
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!isValid)
                }
            }
        }
        .onAppear {
            type = step.handler.type
            handlerID = step.handler.id ?? ""
            instructions = step.instructions
            next = step.nextStatusKey
            back = step.backStatusKey
        }
        .onChange(of: type) { old, new in
            if old != new, new.needsID, !candidates.contains(where: { $0.id == handlerID }) { handlerID = "" }
        }
    }

    private func statusPicker(_ title: LocalizedStringKey, selection: Binding<IssueStatus?>) -> some View {
        Picker(title, selection: selection) {
            Text("Nowhere").tag(IssueStatus?.none)
            ForEach(otherSteps) { other in
                Text(directory.statusDefinition(for: other.statusKey).name).tag(Optional(other.statusKey))
            }
        }
    }

    private func save() async {
        let handler = WorkflowHandler(type: type, id: type.needsID ? handlerID : nil)
        let body = WorkflowHandoffRequest(handler: handler, instructions: instructions, nextStatusKey: next, backStatusKey: back)
        let api = session.api
        let workflowID = workflow.id
        let key = step.statusKey
        if await store.upsert({ try await api.setWorkflowHandoff(workflowID: workflowID, statusKey: key, body) }) != nil { dismiss() }
    }
}
