import MulticaKit
import SwiftUI

/// Multi-select label picker: search, colour swatches, a checkmark per label.
/// Each tap writes immediately, like the web picker.
struct LabelPickerSheet: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    let selected: [IssueLabel]
    let onToggle: (IssueLabel) -> Void
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(filtered) { label in
                    Button {
                        onToggle(label)
                    } label: {
                        HStack {
                            Circle().fill(Color(hex: label.color)).frame(width: 12, height: 12)
                            Text(label.name).foregroundStyle(.primary)
                            Spacer()
                            if selected.contains(where: { $0.id == label.id }) {
                                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selected.contains(where: { $0.id == label.id }) ? .isSelected : [])
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search labels")
            .navigationTitle("Labels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var filtered: [IssueLabel] {
        let all = directory.labels.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !query.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
}

/// Searches issues and returns the one the user picks: used to add blockers
/// and to make an existing issue a sub-issue.
struct IssuePickerSheet: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    @State var search: IssueSearchStore
    let onPick: (MulticaKit.Issue) -> Void

    var body: some View {
        NavigationStack {
            List(search.results) { issue in
                Button {
                    onPick(issue)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        StatusIcon(definition: directory.statusDefinition(for: issue.status))
                        Text(issue.identifier).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        Text(issue.title).lineLimit(1).foregroundStyle(.primary)
                    }
                }
            }
            .overlay {
                if search.query.isEmpty {
                    ContentUnavailableView(
                        "Search Issues", systemImage: "magnifyingglass", description: Text("Type a title or an identifier."))
                } else if search.results.isEmpty && !search.isSearching {
                    ContentUnavailableView.search(text: search.query)
                }
            }
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or identifier")
            .task(id: search.query) { await search.search() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// A date picker sheet for date properties and the start date.
struct DatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    @State private var date: Date
    let onSave: (Date?) -> Void

    init(title: LocalizedStringKey, initial: Date?, onSave: @escaping (Date?) -> Void) {
        self.title = title
        _date = State(initialValue: initial ?? .now)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            DatePicker(title, selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave(date)
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Clear", role: .destructive) {
                            onSave(nil)
                            dismiss()
                        }
                    }
                }
        }
    }
}
