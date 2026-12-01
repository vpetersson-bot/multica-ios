import MulticaKit
import SwiftUI

/// Create or edit an autopilot: title, prompt, who runs it, what a run
/// does, and the project its issues go to.
struct AutopilotFormView: View {
    enum Mode {
        case create
        case edit(Autopilot)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    let mode: Mode
    /// Returns whether the save went through; the sheet stays open otherwise.
    let save: (AutopilotDraft) async -> Bool

    @State private var draft = AutopilotDraft(assignee: ActorRef(type: .agent, id: ""))
    @State private var isSaving = false
    @State private var loaded = false

    private var isCreate: Bool {
        if case .create = mode { return true }
        return false
    }

    private var assignees: [ActorRef] {
        directory.agents.filter { !$0.isArchived }.map { ActorRef(type: .agent, id: $0.id) }
            + directory.squads.map { ActorRef(type: .squad, id: $0.id) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title)
                    TextField("Prompt", text: $draft.description, prompt: Text("What should the agent do each run?"), axis: .vertical)
                        .lineLimit(4...12)
                } footer: {
                    Text("The prompt is the issue description, or the agent's instructions when runs don't create issues.")
                }
                Section {
                    Picker("Assignee", selection: $draft.assignee) {
                        if !assignees.contains(draft.assignee) {
                            Text("Choose").tag(draft.assignee)
                        }
                        ForEach(assignees, id: \.self) { actor in
                            ActorLabel(type: actor.type, id: actor.id).tag(actor)
                        }
                    }
                    Picker("Each run", selection: $draft.executionMode) {
                        Text(AutopilotExecutionMode.createIssue.title).tag(AutopilotExecutionMode.createIssue)
                        Text(AutopilotExecutionMode.runOnly.title).tag(AutopilotExecutionMode.runOnly)
                    }
                    if draft.executionMode == .createIssue {
                        Picker("Project", selection: $draft.projectID) {
                            Text("No project").tag(String?.none)
                            ForEach(directory.projects.filter { $0.archivedAt == nil || $0.id == draft.projectID }) { project in
                                Text(project.title).tag(Optional(project.id))
                            }
                        }
                    }
                } footer: {
                    if draft.assignee.type == .squad {
                        Text("A squad's runs go to its leader.")
                    }
                }
            }
            .desktopForm()
            .navigationTitle(isCreate ? "New Autopilot" : "Edit Autopilot")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isCreate ? "Create" : "Save") {
                        Task {
                            isSaving = true
                            var request = draft
                            if request.executionMode == .runOnly { request.projectID = nil }
                            let ok = await save(request)
                            isSaving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(!draft.isValid || isSaving)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                switch mode {
                case .create:
                    if let first = assignees.first { draft.assignee = first }
                case .edit(let autopilot):
                    draft = AutopilotDraft(autopilot)
                }
            }
        }
        .macSheetFrame()
    }
}
