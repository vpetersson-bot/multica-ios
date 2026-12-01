import MulticaKit
import SwiftUI

struct NewIssueView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory

    @State private var title = ""
    @State private var description = ""
    @State private var status: IssueStatus = .todo
    @State private var priority: IssuePriority = .none
    @State private var assignee: ActorRef?
    @State private var projectID: String?
    @State private var hasDueDate = false
    @State private var dueDate = Date.now
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var titleFocused: Bool

    var defaultAssignee: ActorRef?
    var defaultProjectID: String?
    /// Prefilled from a shortcut or link.
    var initialTitle = ""
    let onCreate: (MulticaKit.Issue) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Issue title", text: $title, axis: .vertical)
                        .font(.headline)
                        .focused($titleFocused)
                    TextField("Add a description… (Markdown supported)", text: $description, axis: .vertical)
                        .lineLimit(4...12)
                }

                Section {
                    Picker(selection: $status) {
                        ForEach(directory.orderedStatuses) { definition in
                            Text(definition.name).tag(definition.key)
                        }
                    } label: {
                        Label {
                            Text("Status")
                        } icon: {
                            StatusIcon(definition: directory.statusDefinition(for: status))
                        }
                    }

                    Picker(selection: $priority) {
                        ForEach(IssuePriority.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    } label: {
                        Label {
                            Text("Priority")
                        } icon: {
                            PriorityIcon(priority: priority)
                        }
                    }

                    Picker(selection: $assignee) {
                        Text("Unassigned").tag(ActorRef?.none)
                        ForEach(directory.assignableActors, id: \.self) { actor in
                            Text(directory.name(of: actor.type, id: actor.id)).tag(Optional(actor))
                        }
                    } label: {
                        Label("Assignee", systemImage: "person")
                    }

                    Picker(selection: $projectID) {
                        Text("No project").tag(String?.none)
                        ForEach(directory.projects.filter { $0.archivedAt == nil }) { project in
                            Text(project.title).tag(Optional(project.id))
                        }
                    } label: {
                        Label("Project", systemImage: "square.stack.3d.up")
                    }

                    Toggle(isOn: $hasDueDate.animation()) {
                        Label("Due date", systemImage: "calendar")
                    }
                    if hasDueDate {
                        DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                    }
                } footer: {
                    if assignee?.type == .agent {
                        Text("Assigning to an agent starts a run as soon as the issue is created.")
                    }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .desktopForm()
            .navigationTitle("New Issue")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Create", action: create)
                            .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(!title.isEmpty || !description.isEmpty)
            .onAppear {
                assignee = assignee ?? defaultAssignee
                projectID = projectID ?? defaultProjectID
                if title.isEmpty { title = initialTitle }
                titleFocused = true
            }
        }
        .macSheetFrame()
    }

    private func create() {
        isSaving = true
        errorMessage = nil
        let request = CreateIssueRequest(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.isEmpty ? nil : description,
            status: status,
            priority: priority,
            assignee: assignee,
            projectID: projectID,
            dueDate: hasDueDate ? DueDate.format(dueDate) : nil
        )
        Task {
            defer { isSaving = false }
            do {
                let issue = try await session.api.createIssue(request)
                onCreate(issue)
                dismiss()
            } catch {
                errorMessage = error.userMessage
            }
        }
    }
}
