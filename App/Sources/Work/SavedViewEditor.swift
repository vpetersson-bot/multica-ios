import MulticaKit
import SwiftUI

/// Creates a saved view from filters and a display, or renames and re-shares
/// an existing one. Filters of an existing view are changed on its screen and
/// saved from there, so what you see is what you save.
struct SavedViewEditor: View {
    enum Mode {
        case create(IssueFilters, IssueDisplay)
        case edit(SavedIssueView)
    }

    @Environment(SavedViewsStore.self) private var views
    @Environment(WorkspaceSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    var onSave: (SavedIssueView) -> Void = { _ in }

    @State private var name = ""
    @State private var visibility: IssueViewVisibility = .private
    @State private var filters = IssueFilters()
    @State private var isSaving = false
    @State private var error: String?
    @State private var loaded = false
    @State private var properties: [IssueProperty] = []

    private var isCreating: Bool {
        if case .create = mode { return true }
        return false
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .submitLabel(.done)
                        .onSubmit { Task { await save() } }
                }
                Section {
                    Picker("Visible To", selection: $visibility) {
                        Label("Only Me", systemImage: "lock").tag(IssueViewVisibility.private)
                        Label("Workspace", systemImage: "person.2").tag(IssueViewVisibility.workspace)
                    }
                } footer: {
                    Text(visibility == .workspace ? "Everyone in the workspace can open this view." : "Only you can see this view.")
                }
                if isCreating {
                    FilterModeForm(filters: $filters, properties: properties)
                }
            }
            .desktopForm()
            .navigationTitle(isCreating ? "New View" : "Edit View")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(isCreating ? "Create" : "Save") { Task { await save() } }
                            .disabled(trimmedName.isEmpty || trimmedName.count > 80)
                    }
                }
            }
            .errorAlert($error)
            .onAppear(perform: load)
            .task {
                guard isCreating, properties.isEmpty, let catalog = try? await session.api.properties() else { return }
                properties = catalog.filter { !$0.archived }
            }
        }
        .macSheetFrame()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .create(let initial, _):
            filters = initial
        case .edit(let view):
            name = view.name
            visibility = view.visibility
        }
    }

    private func save() async {
        guard !trimmedName.isEmpty, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved: SavedIssueView
            switch mode {
            case .create(_, let display):
                saved = try await views.create(name: trimmedName, visibility: visibility, filters: filters, display: display)
            case .edit(let view):
                saved = try await views.update(view, name: trimmedName, visibility: visibility)
            }
            onSave(saved)
            dismiss()
        } catch {
            self.error = error.userMessage
        }
    }
}
