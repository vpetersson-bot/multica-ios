import MulticaKit
import SwiftUI

/// Issue and skill labels. Any member can create, edit and delete them.
struct LabelsSettingsView: View {
    enum Scope: String, CaseIterable {
        case issue, skill

        var title: LocalizedStringKey { self == .issue ? "Issues" : "Skills" }
    }

    @Environment(WorkspaceSession.self) private var session
    @State private var scope: Scope = .issue
    @State private var stores: [Scope: SettingsListStore<IssueLabel>] = [:]
    @State private var query = ""
    @State private var editing: LabelEditorTarget?
    @State private var deleting: IssueLabel?

    private var store: SettingsListStore<IssueLabel>? { stores[scope] }

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Labels")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Labels for", selection: $scope) {
                    ForEach(Scope.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItem(placement: .primaryAction) {
                Button("New Label", systemImage: "plus") { editing = .new }.disabled(session.role == .guest)
            }
        }
        .task(id: scope) {
            if stores[scope] == nil {
                let api = session.api
                let type = scope.rawValue
                stores[scope] = SettingsListStore(order: {
                    $0.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                }) {
                    try await api.labels(resourceType: type)
                }
            }
            await stores[scope]?.refresh()
        }
        .onRealtimeEvent(session) { event in
            if event.domain == "label" { await store?.refresh() }
        }
        .sheet(item: $editing) { target in
            if let store { LabelEditorSheet(target: target, scope: scope, store: store) }
        }
    }

    private func content(_ store: SettingsListStore<IssueLabel>) -> some View {
        let labels = store.items.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            List(labels) { label in
                Button {
                    editing = .edit(label)
                } label: {
                    HStack(spacing: 10) {
                        ColorDot(hex: label.color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label.name).foregroundStyle(.primary)
                            if let description = label.description, !description.isEmpty {
                                Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { deleting = label }
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { editing = .edit(label) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = label }
                }
            }
            .searchable(text: $query, prompt: "Search labels")
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView("No labels", systemImage: "tag", description: Text("Labels group issues across projects."))
                } else if labels.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { label in
            Button("Delete Label", role: .destructive) {
                let api = session.api
                Task { await store.remove(label.id) { try await api.deleteLabel(id: label.id) } }
            }
        } message: { _ in
            Text("It comes off every issue that has it.")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

enum LabelEditorTarget: Identifiable {
    case new
    case edit(IssueLabel)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let label): label.id
        }
    }
}

private struct LabelEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    let target: LabelEditorTarget
    let scope: LabelsSettingsView.Scope
    let store: SettingsListStore<IssueLabel>
    @State private var name = ""
    @State private var description = ""
    @State private var color = SettingsPalette.defaultColor

    private var original: IssueLabel? {
        if case .edit(let label) = target { return label }
        return nil
    }

    private var validName: String? { SettingsName.validate(name, limit: IssueLabel.nameLimit) }
    private var isTaken: Bool {
        guard let validName else { return false }
        return SettingsName.isTaken(validName, among: store.items.filter { $0.id != original?.id }.map(\.name))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        ColorDot(hex: color, size: 14)
                        TextField("Name", text: $name)
                    }
                    TextField("Description", text: $description, axis: .vertical).lineLimit(1...4)
                } footer: {
                    if isTaken { Text("A label with that name already exists.").foregroundStyle(.red) }
                }
                Section("Colour") { ColorSwatchPicker(hex: $color) }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "New Label" : "Edit Label")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(validName == nil || isTaken || store.isMutating)
                }
            }
            .onAppear {
                guard let original else { return }
                name = original.name
                description = original.description ?? ""
                color = original.color
            }
        }
        .macSheetFrame()
    }

    private func save() async {
        guard let validName else { return }
        let api = session.api
        let hex = SettingsPalette.normalized(color) ?? SettingsPalette.defaultColor
        let saved: IssueLabel?
        if let original {
            let body = LabelWriteRequest(name: validName, description: description, color: hex)
            saved = await store.upsert { try await api.updateLabel(id: original.id, body) }
        } else {
            let body = LabelWriteRequest(
                resourceType: scope.rawValue, name: validName, description: description.isEmpty ? nil : description, color: hex)
            saved = await store.upsert { try await api.createLabel(body) }
        }
        if saved != nil { dismiss() }
    }
}
