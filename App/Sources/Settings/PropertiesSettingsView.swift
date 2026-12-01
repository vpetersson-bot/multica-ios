import MulticaKit
import SwiftUI

/// Custom issue properties. Owners and admins create, edit, archive and
/// restore them; there is no delete, like on the web.
struct PropertiesSettingsView: View {
    let canEdit: Bool

    @Environment(WorkspaceSession.self) private var session
    @State private var store: SettingsListStore<PropertyDefinition>?
    @State private var editing: PropertyEditorTarget?
    @State private var archiving: PropertyDefinition?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Properties")
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Property", systemImage: "plus") { editing = .new }
                        .disabled((store?.items.filter { !$0.archived }.count ?? 0) >= PropertyDefinition.activeLimit)
                }
            }
        }
        .task {
            if store == nil {
                let api = session.api
                store = SettingsListStore(order: { $0.sorted { $0.position < $1.position } }) { try await api.propertyCatalog() }
            }
            await store?.refresh()
        }
        .sheet(item: $editing) { target in
            if let store { PropertyEditorSheet(target: target, store: store) }
        }
    }

    private func content(_ store: SettingsListStore<PropertyDefinition>) -> some View {
        let active = store.items.filter { !$0.archived }
        let archived = store.items.filter(\.archived)
        let api = session.api
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            List {
                if !canEdit { ReadOnlyNotice() }
                Section {
                    ForEach(active) { property in
                        row(property)
                            .swipeActions {
                                if canEdit { Button("Archive") { archiving = property }.tint(.orange) }
                            }
                    }
                } header: {
                    Text("\(active.count) of \(PropertyDefinition.activeLimit)")
                } footer: {
                    Text("Properties add your own fields to every issue, like effort or customer.")
                }
                if !archived.isEmpty {
                    Section("Archived") {
                        ForEach(archived) { property in
                            row(property)
                                .foregroundStyle(.secondary)
                                .swipeActions {
                                    if canEdit, active.count < PropertyDefinition.activeLimit {
                                        Button("Restore") {
                                            Task {
                                                await store.upsert {
                                                    try await api.updatePropertyDefinition(
                                                        id: property.id, UpdatePropertyRequest(archived: false))
                                                }
                                            }
                                        }
                                        .tint(.green)
                                    }
                                }
                        }
                    }
                }
            }
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView("No properties", systemImage: "list.bullet.rectangle")
                }
            }
        }
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Archive \(archiving?.name ?? "")?", isPresented: Binding(get: { archiving != nil }, set: { if !$0 { archiving = nil } }),
            titleVisibility: .visible, presenting: archiving
        ) { property in
            Button("Archive Property", role: .destructive) {
                Task {
                    await store.upsert { try await api.updatePropertyDefinition(id: property.id, UpdatePropertyRequest(archived: true)) }
                }
            }
        } message: { property in
            Text("It's hidden from issues. Values on \(property.usageCount) issues are kept and come back if you restore it.")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func row(_ property: PropertyDefinition) -> some View {
        Button {
            if canEdit { editing = .edit(property) }
        } label: {
            HStack {
                Image(systemName: PropertyTypeText.systemImage(property.type)).foregroundStyle(.secondary).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(property.name).foregroundStyle(.primary)
                    Text(PropertyTypeText.title(property.type)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if property.usageCount > 0 {
                    Text("\(property.usageCount) issues").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(!canEdit)
    }
}

enum PropertyTypeText {
    static func title(_ type: PropertyType) -> LocalizedStringKey {
        switch type {
        case .text: "Text"
        case .number: "Number"
        case .select: "Select"
        case .multiSelect: "Multi-select"
        case .date: "Date"
        case .checkbox: "Checkbox"
        case .url: "Link"
        case .actor: "Person or agent"
        case .multiActor: "People and agents"
        case .multiText: "Text list"
        case .multiURL: "Links"
        default: LocalizedStringKey(type.rawValue)
        }
    }

    static func systemImage(_ type: PropertyType) -> String {
        switch type {
        case .number: "number"
        case .select: "chevron.down.circle"
        case .multiSelect: "checklist"
        case .date: "calendar"
        case .checkbox: "checkmark.square"
        case .url, .multiURL: "link"
        case .actor, .multiActor: "person.crop.circle"
        default: "textformat"
        }
    }
}

enum PropertyEditorTarget: Identifiable {
    case new
    case edit(PropertyDefinition)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let property): property.id
        }
    }
}

private struct PropertyEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    let target: PropertyEditorTarget
    let store: SettingsListStore<PropertyDefinition>
    @State private var name = ""
    @State private var description = ""
    @State private var type: PropertyType = .text
    @State private var options: [PropertyOption] = []

    private var original: PropertyDefinition? {
        if case .edit(let property) = target { return property }
        return nil
    }

    private var problem: PropertyDefinition.NameProblem? {
        PropertyDefinition.nameProblem(name, others: store.items.filter { $0.id != original?.id })
    }
    private var cleanedOptions: [PropertyOption]? { type.hasOptions ? PropertyDefinition.cleanedOptions(options) : [] }
    private var isValid: Bool {
        problem == nil && cleanedOptions != nil && description.count <= PropertyDefinition.descriptionLimit
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical).lineLimit(1...4)
                } footer: {
                    switch problem {
                    case .reserved: Text("That name is used by a built-in field.").foregroundStyle(.red)
                    case .taken: Text("A property with that name already exists.").foregroundStyle(.red)
                    default: EmptyView()
                    }
                }
                Section {
                    if let original {
                        LabeledContent("Type") { Text(PropertyTypeText.title(original.type)) }
                    } else {
                        Picker("Type", selection: $type) {
                            ForEach(PropertyType.allCases, id: \.self) { type in
                                Label(PropertyTypeText.title(type), systemImage: PropertyTypeText.systemImage(type)).tag(type)
                            }
                        }
                    }
                } footer: {
                    if original != nil { Text("A property's type can't change.") }
                }
                if type.hasOptions {
                    Section("Options") {
                        ForEach($options) { $option in
                            HStack {
                                Menu {
                                    ForEach(SettingsPalette.colors, id: \.self) { color in
                                        Button {
                                            option.color = color
                                        } label: {
                                            Label(color, systemImage: option.color == color ? "checkmark.circle.fill" : "circle.fill")
                                        }
                                    }
                                } label: {
                                    ColorDot(hex: option.color, size: 16)
                                }
                                .accessibilityLabel("Colour")
                                TextField("Option", text: $option.name)
                            }
                        }
                        .onDelete { options.remove(atOffsets: $0) }
                        .onMove { options.move(fromOffsets: $0, toOffset: $1) }
                        Button("Add Option", systemImage: "plus") {
                            options.append(
                                PropertyOption(name: "", color: SettingsPalette.colors[options.count % SettingsPalette.colors.count]))
                        }
                        .disabled(options.count >= PropertyDefinition.optionLimit)
                    }
                }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "New Property" : "Edit Property")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!isValid || store.isMutating)
                }
            }
            .onAppear {
                if let original {
                    name = original.name
                    description = original.description ?? ""
                    type = original.type
                    options = original.config.options ?? []
                }
                if options.isEmpty { options = [PropertyOption(name: "", color: SettingsPalette.colors[0])] }
            }
        }
        .macSheetFrame()
    }

    private func save() async {
        guard let trimmed = SettingsName.validate(name, limit: PropertyDefinition.nameLimit), let cleaned = cleanedOptions else { return }
        let api = session.api
        let config = type.hasOptions ? PropertyConfig(options: cleaned) : nil
        let saved: PropertyDefinition?
        if let original {
            let body = UpdatePropertyRequest(name: trimmed, description: description, config: config)
            saved = await store.upsert { try await api.updatePropertyDefinition(id: original.id, body) }
        } else {
            let body = CreatePropertyRequest(
                name: trimmed, type: type, description: description.isEmpty ? nil : description, config: config)
            saved = await store.upsert { try await api.createPropertyDefinition(body) }
        }
        if saved != nil { dismiss() }
    }
}
