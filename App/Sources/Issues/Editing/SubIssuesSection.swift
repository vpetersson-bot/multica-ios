import MulticaKit
import SwiftUI

/// Sub-issues grouped by stage with a progress ring, as on web. Add a new
/// one, adopt an existing issue, change a row's stage or status from its
/// context menu, or reorder across stages in the reorder sheet.
struct SubIssuesSection: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let store: SubIssuesStore
    let canEdit: Bool
    @State private var showNew = false
    @State private var showAdopt = false
    @State private var showReorder = false
    @State private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if !collapsed {
                if store.children.isEmpty {
                    if canEdit {
                        Button("Add Sub-issues", systemImage: "plus") { showNew = true }
                            .font(.subheadline)
                    }
                } else {
                    rows
                }
            }
        }
        .sheet(isPresented: $showNew) {
            NewSubIssueSheet(maxStage: store.maxStage) { title, stage in
                await store.create(title: title, stage: stage) != nil
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showAdopt) {
            IssuePickerSheet(
                title: "Add Existing Issue",
                search: IssueSearchStore(api: session.api, excluding: Set(store.children.map(\.id) + [store.parentID]))
            ) { issue in
                Task { await store.adopt(issueID: issue.id) }
            }
        }
        .sheet(isPresented: $showReorder) {
            ReorderSubIssuesSheet(store: store)
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.snappy) { collapsed.toggle() }
            } label: {
                Label("Sub-issues", systemImage: "chevron.down")
                    .labelStyle(TrailingChevronLabelStyle(collapsed: collapsed))
                    .font(.headline)
            }
            .buttonStyle(.plain)
            if !store.children.isEmpty {
                HStack(spacing: 4) {
                    ProgressRing(progress: store.progress).frame(width: 12, height: 12)
                    Text(verbatim: "\(store.doneCount)/\(store.children.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.fill.tertiary, in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("\(store.doneCount) of \(store.children.count) done"))
            }
            Spacer()
            if canEdit {
                Menu {
                    Button("New Sub-issue", systemImage: "plus") { showNew = true }
                    Button("Add Existing Issue", systemImage: "link") { showAdopt = true }
                    if store.children.count > 1 {
                        Button("Reorder", systemImage: "arrow.up.arrow.down") { showReorder = true }
                    }
                } label: {
                    Label("Add Sub-issue", systemImage: "plus")
                        .labelStyle(.iconOnly)
                }
                .inlineMenuStyle()
                .accessibilityIdentifier("issue.subissues.menu")
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(store.groups) { group in
                if store.isStaged {
                    Text(group.stage.map { "Stage \($0)" } ?? String(localized: "No stage"))
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.fill.quaternary)
                }
                ForEach(group.issues) { child in
                    row(child)
                    Divider().padding(.leading, 40)
                }
            }
        }
        .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func row(_ child: MulticaKit.Issue) -> some View {
        NavigationLink(value: IssueRoute(id: child.id)) {
            HStack(spacing: 10) {
                StatusIcon(definition: directory.statusDefinition(for: child.status))
                Text(child.identifier).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(child.title).lineLimit(1).foregroundStyle(.primary)
                Spacer(minLength: 4)
                if let assignee = child.assignee {
                    Avatar(
                        name: directory.name(of: assignee.type, id: assignee.id),
                        url: directory.avatarURL(of: assignee.type, id: assignee.id), isAgent: assignee.type == .agent, size: 18)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if canEdit {
                Menu("Status", systemImage: "circle.dotted") {
                    ForEach(directory.orderedStatuses) { definition in
                        Button(definition.name) { Task { await store.setStatus(definition.key, for: child) } }
                    }
                }
                StageMenu(current: child.stage, maxStage: store.maxStage) { stage in
                    Task { await store.setStage(stage, for: child) }
                }
                Button("Remove from Parent", systemImage: "minus.circle", role: .destructive) {
                    Task { await store.remove(child) }
                }
            }
        }
    }
}

/// "Stage 1…N, a new stage, or none" — the stage choices the web offers.
struct StageMenu<MenuLabel: View>: View {
    let current: Int?
    let maxStage: Int
    let onSelect: (Int?) -> Void
    @ViewBuilder var label: () -> MenuLabel

    var body: some View {
        Menu {
            Picker("Stage", selection: Binding(get: { current }, set: { onSelect($0) })) {
                Text("No stage").tag(Int?.none)
                if maxStage >= 1 {
                    ForEach(Array(1...maxStage), id: \.self) { stage in
                        Text("Stage \(stage)").tag(Int?.some(stage))
                    }
                }
                Text("New Stage \(maxStage + 1)").tag(Int?.some(maxStage + 1))
            }
        } label: {
            label()
        }
        .inlineMenuStyle()
    }
}

extension StageMenu where MenuLabel == Label<Text, Image> {
    init(current: Int?, maxStage: Int, onSelect: @escaping (Int?) -> Void) {
        self.init(current: current, maxStage: maxStage, onSelect: onSelect) {
            Label("Stage", systemImage: "square.stack.3d.down.right")
        }
    }
}

/// Drag rows to reorder; a row dropped among another stage's rows joins it.
struct ReorderSubIssuesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    let store: SubIssuesStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.groups.flatMap(\.issues)) { child in
                        HStack(spacing: 10) {
                            StatusIcon(definition: directory.statusDefinition(for: child.status))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(child.title).lineLimit(1)
                                Text(child.identifier).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StageMenu(current: child.stage, maxStage: store.maxStage) { stage in
                                Task { await store.setStage(stage, for: child) }
                            }
                            .labelStyle(StageBadgeLabelStyle(stage: child.stage))
                        }
                    }
                    .onMove { source, destination in
                        Task { await store.move(fromOffsets: source, toOffset: destination) }
                    }
                } footer: {
                    Text("Sub-issues run stage by stage: a later stage starts once every earlier one is closed.")
                }
            }
            .alwaysEditing()
            .navigationTitle("Reorder Sub-issues")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .macSheetFrame()
    }
}

private struct StageBadgeLabelStyle: LabelStyle {
    let stage: Int?
    func makeBody(configuration: Configuration) -> some View {
        Text(stage.map { "S\($0)" } ?? "—")
            .font(.caption.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.fill.tertiary, in: Capsule())
            .accessibilityLabel(stage.map { Text("Stage \($0)") } ?? Text("No stage"))
    }
}

private struct TrailingChevronLabelStyle: LabelStyle {
    let collapsed: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(collapsed ? -90 : 0))
        }
    }
}

struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 2)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct NewSubIssueSheet: View {
    @Environment(\.dismiss) private var dismiss
    let maxStage: Int
    let create: (String, Int?) async -> Bool
    @State private var title = ""
    @State private var stage: Int?
    @State private var isSaving = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("Sub-issue title", text: $title, axis: .vertical)
                    .focused($focused)
                    .accessibilityIdentifier("subissue.title")
                Picker("Stage", selection: $stage) {
                    Text("No stage").tag(Int?.none)
                    ForEach(Array(1...(maxStage + 1)), id: \.self) { Text("Stage \($0)").tag(Int?.some($0)) }
                }
            }
            .desktopForm()
            .navigationTitle("New Sub-issue")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        isSaving = true
                        Task {
                            if await create(title, stage) { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .macSheetFrame()
    }
}
