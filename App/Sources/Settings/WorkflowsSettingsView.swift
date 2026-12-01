import MulticaKit
import SwiftUI

/// Workflows and the status catalog they draw from. Any member creates a
/// workflow; owners edit theirs and admins edit all. Statuses are managed
/// by admins.
struct WorkflowsSettingsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var workflows: SettingsListStore<IssueWorkflow>?
    @State private var statuses: StatusCatalogStore?
    @State private var showNewWorkflow = false
    @State private var editingStatus: StatusEditorTarget?
    @State private var archiving: IssueStatusDefinition?
    @State private var showArchived = false
    #if os(iOS)
        @State private var editMode: EditMode = .inactive
    #endif

    var body: some View {
        Group {
            if let workflows, let statuses {
                content(workflows, statuses)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Workflows")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("New Workflow", systemImage: "arrow.triangle.branch") { showNewWorkflow = true }
                    if session.isAdmin {
                        Button("New Status", systemImage: "circle.dashed") { editingStatus = .new }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
            #if os(iOS)
                // Mac lists reorder by dragging, without an edit mode.
                if session.isAdmin {
                    ToolbarItem(placement: .trailingBar) { EditButton() }
                }
            #endif
        }
        #if os(iOS)
            .environment(\.editMode, $editMode)
        #endif
        .task {
            let api = session.api
            if workflows == nil { workflows = SettingsListStore(order: IssueWorkflow.ordered) { try await api.issueWorkflows() } }
            if statuses == nil { statuses = StatusCatalogStore(api: api) }
            await workflows?.refresh()
            await statuses?.refresh()
        }
        .sheet(isPresented: $showNewWorkflow) {
            if let workflows { NewWorkflowSheet(store: workflows) }
        }
        .sheet(item: $editingStatus) { target in
            if let statuses { StatusEditorSheet(target: target, store: statuses) }
        }
    }

    private func content(_ workflows: SettingsListStore<IssueWorkflow>, _ statuses: StatusCatalogStore) -> some View {
        LoadingContent(state: workflows.state, retry: workflows.refresh) { _ in
            List {
                Section {
                    ForEach(workflows.items) { workflow in
                        NavigationLink {
                            WorkflowDetailView(workflowID: workflow.id, store: workflows, statuses: statuses)
                        } label: {
                            WorkflowRow(workflow: workflow)
                        }
                    }
                } header: {
                    Text("Workflows")
                } footer: {
                    Text("A workflow picks the columns a project's issues move through and who picks them up at each step.")
                }

                if !session.isAdmin { ReadOnlyNotice(text: "Only owners and admins can change statuses.") }

                ForEach(statuses.grouped.map { $0.0 }, id: \.self) { category in
                    let rows = statuses.grouped.first { $0.0 == category }?.1 ?? []
                    Section {
                        ForEach(rows) { status in
                            statusRow(status)
                        }
                        .onMove { source, destination in
                            Task { await statuses.move(in: category, from: source, to: destination) }
                        }
                        .moveDisabled(!session.isAdmin || rows.count < 2)
                    } header: {
                        Text(CategoryText(category: category).title)
                    }
                }

                if !statuses.archived.isEmpty {
                    Section {
                        DisclosureGroup("Archived (\(statuses.archived.count))", isExpanded: $showArchived) {
                            ForEach(statuses.archived) { status in
                                StatusLabel(status: status).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .refreshable {
            await workflows.refresh()
            await statuses.refresh()
        }
        .confirmationDialog(
            "Archive \(archiving?.name ?? "")?", isPresented: Binding(get: { archiving != nil }, set: { if !$0 { archiving = nil } }),
            titleVisibility: .visible, presenting: archiving
        ) { status in
            Button("Archive Status", role: .destructive) { Task { await statuses.archive(status) } }
        } message: { _ in
            Text("Move its issues to another status and take it out of every workflow first.")
        }
        .errorAlert(
            Binding(
                get: { workflows.mutationError ?? statuses.list.mutationError },
                set: {
                    if $0 == nil {
                        workflows.clearError()
                        statuses.list.clearError()
                    }
                }))
    }

    @ViewBuilder
    private func statusRow(_ status: IssueStatusDefinition) -> some View {
        let editable = session.isAdmin && !status.isSystem
        StatusLabel(status: status)
            .contentShape(Rectangle())
            .onTapGesture { if editable { editingStatus = .edit(status) } }
            .swipeActions {
                if editable {
                    Button("Archive") { archiving = status }.tint(.orange)
                }
            }
            .contextMenu {
                if editable {
                    Button("Edit", systemImage: "pencil") { editingStatus = .edit(status) }
                    Button("Archive", systemImage: "archivebox") { archiving = status }
                }
            }
    }
}

struct CategoryText {
    let category: IssueStatusCategory

    var title: LocalizedStringKey {
        switch category.normalized {
        case .unstarted: "Not Started"
        case .started: "Started"
        case .done: "Done"
        case .closed: "Closed"
        default: LocalizedStringKey(category.rawValue.capitalized)
        }
    }
}

private struct StatusLabel: View {
    let status: IssueStatusDefinition

    var body: some View {
        HStack(spacing: 10) {
            StatusIcon(definition: status)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.name)
                if let description = status.description, !description.isEmpty {
                    Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            if status.isSystem {
                Text("Built-in").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

private struct WorkflowRow: View {
    let workflow: IssueWorkflow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(workflow.name)
                if workflow.isDefault {
                    Text("Default").font(.caption).padding(.horizontal, 6).padding(.vertical, 1).background(.quaternary, in: Capsule())
                }
            }
            Text(summary).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        let steps = String(localized: "\(workflow.steps.count) steps")
        guard !workflow.isDefault else { return steps }
        return steps + " · " + String(localized: "\(workflow.projectIDs.count) projects")
    }
}

enum StatusEditorTarget: Identifiable {
    case new
    case edit(IssueStatusDefinition)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let status): status.id
        }
    }
}

/// Name, description, colour and icon; category is chosen once, on create.
private struct StatusEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let target: StatusEditorTarget
    let store: StatusCatalogStore
    @State private var name = ""
    @State private var description = ""
    @State private var category: IssueStatusCategory = .started
    @State private var color = SettingsPalette.defaultColor
    @State private var icon = ""
    @State private var isSaving = false

    private var original: IssueStatusDefinition? {
        if case .edit(let status) = target { return status }
        return nil
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool {
        !trimmed.isEmpty && trimmed.count <= IssueStatusDefinition.nameLimit
            && description.count <= IssueStatusDefinition.descriptionLimit
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical).lineLimit(1...4)
                }
                Section("Category") {
                    if let original {
                        LabeledContent("Category") { Text(CategoryText(category: original.category).title) }
                    } else {
                        Picker("Category", selection: $category) {
                            ForEach(IssueStatusCategory.displayOrder, id: \.self) { category in
                                Text(CategoryText(category: category).title).tag(category)
                            }
                        }
                    }
                }
                Section("Icon") {
                    Picker("Icon", selection: $icon) {
                        Text("Category default").tag("")
                        ForEach(IssueStatusDefinition.iconOptions, id: \.self) { option in
                            Label {
                                Text(option.replacingOccurrences(of: "_", with: " ").capitalized)
                            } icon: {
                                StatusIcon(definition: preview(icon: option))
                            }
                            .tag(option)
                        }
                    }
                }
                Section("Colour") { ColorSwatchPicker(hex: $color) }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "New Status" : "Edit Status")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!isValid || isSaving)
                }
            }
            .onAppear {
                guard let original else { return }
                name = original.name
                description = original.description ?? ""
                color = original.color
                icon = original.icon ?? ""
            }
        }
        .macSheetFrame()
    }

    private func preview(icon: String) -> IssueStatusDefinition {
        IssueStatusDefinition(
            id: "preview", key: "preview", name: trimmed, category: original?.category ?? category, color: color, icon: icon,
            isSystem: false, position: 0)
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let hex = SettingsPalette.normalized(color) ?? SettingsPalette.defaultColor
        let saved: IssueStatusDefinition?
        if let original {
            saved = await store.update(
                original, UpdateIssueStatusRequest(name: trimmed, description: description, color: hex, icon: icon))
        } else {
            saved = await store.create(
                CreateIssueStatusRequest(
                    name: trimmed, description: description.isEmpty ? nil : description, category: category, color: hex,
                    icon: icon.isEmpty ? nil : icon))
        }
        if saved != nil { dismiss() }
    }
}

private struct NewWorkflowSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    let store: SettingsListStore<IssueWorkflow>
    @State private var name = ""
    @State private var description = ""
    @State private var isSaving = false

    private var validName: String? { IssueWorkflow.validateName(name, others: store.items) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical).lineLimit(1...4)
                } footer: {
                    Text("Starts with Todo, In Progress, In Review, Done and Cancelled. Set who picks up each step once it's created.")
                }
            }
            .desktopForm()
            .navigationTitle("New Workflow")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard let validName else { return }
                        isSaving = true
                        let api = session.api
                        let body = IssueWorkflowWriteRequest(
                            name: validName, description: description, steps: IssueWorkflowWriteRequest.baseSteps)
                        Task {
                            if await store.upsert({ try await api.createIssueWorkflow(body) }) != nil { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(validName == nil || description.count > IssueWorkflow.descriptionLimit || isSaving)
                }
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium])
    }
}
