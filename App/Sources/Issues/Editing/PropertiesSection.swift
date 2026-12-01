import MulticaKit
import SwiftUI

/// The workspace's custom properties as rows with a typed editor each:
/// menus for selects and people, a toggle for checkboxes, a calendar for
/// dates and a text sheet for text, numbers, links and lists.
struct PropertiesSection: View {
    let store: IssueDetailStore
    let issue: MulticaKit.Issue
    let canEdit: Bool
    @State private var expanded = true

    var body: some View {
        if !store.propertyCatalog.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
                VStack(spacing: 0) {
                    ForEach(store.propertyCatalog) { property in
                        PropertyRow(property: property, value: issue.properties[property.id], canEdit: canEdit) { value in
                            Task { await store.setProperty(property, to: value) }
                        }
                        if property.id != store.propertyCatalog.last?.id { Divider() }
                    }
                }
                .padding(.top, 6)
            } label: {
                Text("Properties").font(.headline).foregroundStyle(.primary)
            }
            .tint(.secondary)
        }
    }
}

private struct PropertyRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let property: IssueProperty
    let value: JSONValue?
    let canEdit: Bool
    let onChange: (JSONValue?) -> Void
    @State private var editingText = false
    @State private var editingDate = false

    var body: some View {
        LabeledContent {
            editor
                .disabled(!canEdit || !property.type.isKnown)
        } label: {
            Text(property.name).foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(.vertical, 8)
        .sheet(isPresented: $editingText) {
            PropertyTextSheet(property: property, initial: textValue) { text in
                onChange(encodeText(text))
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $editingDate) {
            DatePickerSheet(title: LocalizedStringKey(property.name), initial: IssuePropertyValue.string(value).flatMap(DueDate.parse)) {
                date in
                onChange(date.map { .string(DueDate.format($0)) })
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch property.type {
        case .checkbox:
            Toggle(property.name, isOn: Binding(get: { IssuePropertyValue.bool(value) }, set: { onChange(.bool($0)) }))
                .labelsHidden()
        case .select:
            Menu {
                Button("None") { onChange(nil) }
                ForEach(property.options) { option in
                    Button {
                        onChange(.string(option.id))
                    } label: {
                        if IssuePropertyValue.string(value) == option.id {
                            Label(option.name, systemImage: "checkmark")
                        } else {
                            Text(option.name)
                        }
                    }
                }
            } label: {
                valueLabel(IssuePropertyValue.string(value).flatMap { property.option(id: $0) }.map { [$0] } ?? [])
            }
            .inlineMenuStyle()
        case .multiSelect:
            Menu {
                ForEach(property.options) { option in
                    Toggle(
                        option.name,
                        isOn: Binding(
                            get: { IssuePropertyValue.strings(value).contains(option.id) },
                            set: { _ in
                                let next = IssuePropertyValue.toggling(option: option.id, in: value, catalog: property.options)
                                onChange(.array(next.map(JSONValue.string)))
                            }))
                }
            } label: {
                valueLabel(IssuePropertyValue.strings(value).compactMap { property.option(id: $0) })
            }
            .inlineMenuStyle()
            .keepsMenuOpen()
        case .actor, .multiActor:
            actorMenu
        case .date:
            Button(
                IssuePropertyValue.string(value).flatMap(DueDate.parse)?.formatted(date: .abbreviated, time: .omitted)
                    ?? String(localized: "Empty")
            ) {
                editingDate = true
            }
            .foregroundStyle(value == nil ? .secondary : .primary)
        case .url where linkURL != nil:
            HStack {
                Link(IssuePropertyValue.string(value) ?? "", destination: linkURL!)
                    .lineLimit(1)
                Button("Edit", systemImage: "pencil") { editingText = true }.labelStyle(.iconOnly)
            }
        default:
            Button(displayText.isEmpty ? String(localized: "Empty") : displayText) { editingText = true }
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(displayText.isEmpty ? .secondary : .primary)
        }
    }

    @ViewBuilder
    private var actorMenu: some View {
        let ids = IssuePropertyValue.memberIDs(value)
        let locked = IssuePropertyValue.hasUnknownActor(value) && property.type == .actor
        Menu {
            if property.type == .actor {
                Button("None") { onChange(nil) }
            }
            ForEach(directory.members) { member in
                Button {
                    if property.type == .actor {
                        onChange(.string("member:\(member.userID)"))
                    } else {
                        onChange(.array(IssuePropertyValue.toggling(member: member.userID, in: value).map(JSONValue.string)))
                    }
                } label: {
                    if ids.contains(member.userID) { Label(member.name, systemImage: "checkmark") } else { Text(member.name) }
                }
            }
        } label: {
            Text(ids.isEmpty ? String(localized: "Empty") : ids.map { directory.name(of: .member, id: $0) }.formatted(.list(type: .and)))
                .foregroundStyle(ids.isEmpty ? .secondary : .primary)
                .lineLimit(1)
        }
        .inlineMenuStyle()
        .disabled(locked)
    }

    private func valueLabel(_ options: [IssuePropertyOption]) -> some View {
        HStack(spacing: 4) {
            if options.isEmpty {
                Text("Empty").foregroundStyle(.secondary)
            }
            ForEach(options) { option in
                HStack(spacing: 4) {
                    Circle().fill(Color(hex: option.color)).frame(width: 7, height: 7)
                    Text(option.name)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color(hex: option.color).opacity(0.15), in: Capsule())
            }
        }
        .lineLimit(1)
    }

    private var linkURL: URL? {
        guard let string = IssuePropertyValue.string(value), let url = URL(string: string), url.scheme != nil else { return nil }
        return url
    }

    private var textValue: String {
        property.type.isList ? IssuePropertyValue.strings(value).joined(separator: "\n") : (IssuePropertyValue.string(value) ?? "")
    }

    private var displayText: String {
        property.type.isList ? IssuePropertyValue.strings(value).joined(separator: ", ") : (IssuePropertyValue.string(value) ?? "")
    }

    private func encodeText(_ text: String) -> JSONValue? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        switch property.type {
        case .number: return Double(trimmed.replacingOccurrences(of: ",", with: ".")).map(JSONValue.number)
        case .multiText, .multiURL:
            let items = trimmed.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return .array(items.map(JSONValue.string))
        default: return .string(trimmed)
        }
    }
}

private struct PropertyTextSheet: View {
    @Environment(\.dismiss) private var dismiss
    let property: IssueProperty
    @State var initial: String
    let onSave: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(property.name, text: $initial, axis: .vertical)
                        .lineLimit(property.type.isList ? 4...12 : 1...6)
                        .entryKeyboard(keyboard)
                        .textCapitalization(property.type == .url || property.type == .multiURL ? .never : .sentences)
                } footer: {
                    if property.type.isList {
                        Text("One item per line.")
                    } else if let description = property.description {
                        Text(description)
                    }
                }
            }
            .desktopForm()
            .navigationTitle(property.name)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(initial)
                        dismiss()
                    }
                }
            }
        }
        .macSheetFrame()
    }

    private var keyboard: EntryKeyboard {
        switch property.type {
        case .number: .decimal
        case .url, .multiURL: .url
        default: .standard
        }
    }
}
