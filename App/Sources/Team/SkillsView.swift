import MulticaKit
import SwiftUI

/// The workspace's skills: reusable instructions agents load on demand.
struct SkillsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: SkillsStore?
    @State private var query = ""
    @State private var creating = false
    @State private var importing = false
    @State private var opened: SkillSummary?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Skills")
        .searchable(text: $query, prompt: Text("Search skills"))
        .task {
            if store == nil { store = SkillsStore(api: session.api) }
            await store?.refresh()
        }
    }

    private func content(_ store: SkillsStore) -> some View {
        let permissions = session.teamPermissions(directory)
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            let skills = store.skills(matching: query)
            List(skills) { skill in
                NavigationLink {
                    SkillDetailView(summary: skill, list: store)
                } label: {
                    SkillRow(skill: skill)
                }
                .swipeActions {
                    if permissions.canEdit(skill) {
                        Button("Delete", systemImage: "trash", role: .destructive) { Task { _ = await store.delete(skill) } }
                    }
                }
            }
            .overlay {
                if skills.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "No skills" : "No matches", systemImage: "book.closed",
                        description: Text("Skills are instructions and scripts agents load when a task calls for them."))
                }
            }
        }
        .toolbar {
            if permissions.canCreate {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New Skill", systemImage: "square.and.pencil") { creating = true }
                        Button("Import from URL", systemImage: "link") { importing = true }
                    } label: {
                        Label("Add Skill", systemImage: "plus")
                    }
                }
            }
        }
        .sheet(isPresented: $creating) {
            SkillFormView(skill: nil) { body in
                guard let skill = await store.create(body) else { return false }
                opened = skill.summary
                return true
            }
        }
        .sheet(isPresented: $importing) {
            SkillImportView(store: store) { opened = $0.summary }
        }
        .navigationDestination(item: $opened) { SkillDetailView(summary: $0, list: store) }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

struct SkillRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let skill: SkillSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(skill.name)
            if !skill.description.isEmpty {
                Text(skill.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 6) {
                if let authorID = skill.createdBy, let author = directory.member(userID: authorID) { Text(author.name) }
                if let updated = skill.updatedAt { Text(updated.relative) }
                if skill.sourceURL != nil { Image(systemName: "link").accessibilityLabel(Text("Imported")) }
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
    }
}

/// A skill's `SKILL.md` rendered, with its supporting files.
struct SkillDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var store: SkillDetailStore?
    @State private var editing = false
    @State private var confirmDelete = false
    let summary: SkillSummary
    let list: SkillsStore

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.skill, retry: store.refresh) { skill in
                    content(skill, store: store)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store?.skill.value?.summary.name ?? summary.name)
        .inlineNavigationTitle()
        .task {
            if store == nil { store = SkillDetailStore(api: session.api, skillID: summary.id) }
            await store?.refresh()
        }
    }

    private func content(_ skill: Skill, store: SkillDetailStore) -> some View {
        let canEdit = session.teamPermissions(directory).canEdit(skill.summary)
        return List {
            Section {
                if !skill.summary.description.isEmpty { Text(skill.summary.description) }
                if let authorID = skill.summary.createdBy, let author = directory.member(userID: authorID) {
                    LabeledContent("Created by", value: author.name)
                }
                if let updated = skill.summary.updatedAt {
                    LabeledContent("Updated", value: updated.formatted(date: .abbreviated, time: .shortened))
                }
                if let source = skill.summary.sourceURL, let url = URL(string: source) {
                    Link(destination: url) { Label(source, systemImage: "link").lineLimit(1) }
                }
            }
            Section("SKILL.md") {
                if skill.content.isEmpty {
                    Text("Empty").foregroundStyle(.secondary)
                } else {
                    MarkdownText(source: skill.content)
                }
            }
            if !skill.files.isEmpty {
                Section("Files") {
                    ForEach(skill.files) { file in
                        NavigationLink {
                            ScrollView {
                                Text(file.content)
                                    .font(.callout.monospaced())
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                            }
                            .navigationTitle(file.path)
                            .inlineNavigationTitle()
                        } label: {
                            Label(file.path, systemImage: "doc.text")
                        }
                    }
                }
            }
            if canEdit {
                Section {
                    Button("Delete Skill", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .groupedListStyle()
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit", systemImage: "pencil") { editing = true }
                }
            }
        }
        .sheet(isPresented: $editing) {
            SkillFormView(skill: skill) { body in
                guard let saved = await store.save(body) else { return false }
                list.upsert(saved.summary)
                return true
            }
        }
        .confirmationDialog("Delete \(skill.summary.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Skill", role: .destructive) {
                Task { if await list.delete(skill.summary) { dismiss() } }
            }
        } message: {
            Text("Agents using it lose it on their next run.")
        }
        .refreshable { await store.refresh() }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

/// Create or edit a skill's name, description and `SKILL.md`.
struct SkillFormView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var description: String
    @State private var content: String
    @State private var isSaving = false
    let skill: Skill?
    let onSave: (SkillWriteRequest) async -> Bool

    init(skill: Skill?, onSave: @escaping (SkillWriteRequest) async -> Bool) {
        self.skill = skill
        self.onSave = onSave
        _name = State(initialValue: skill?.summary.name ?? "")
        _description = State(initialValue: skill?.summary.description ?? "")
        _content = State(initialValue: skill?.content ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .autocorrectionDisabled()
                    TextField("Description", text: $description, axis: .vertical).lineLimit(2...4)
                } footer: {
                    Text("Agents read the description to decide when to load the skill.")
                }
                Section("SKILL.md") {
                    TextEditor(text: $content)
                        .font(.callout.monospaced())
                        .frame(minHeight: 240)
                }
            }
            .desktopForm()
            .navigationTitle(skill == nil ? "New Skill" : "Edit Skill")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(skill == nil ? "Create" : "Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
        }
        .macSheetFrame()
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var body = SkillWriteRequest()
        if let skill {
            if trimmed != skill.summary.name { body.name = trimmed }
            if description != skill.summary.description { body.description = description }
            if content != skill.content { body.content = content }
        } else {
            body = SkillWriteRequest(name: trimmed, description: description, content: content)
        }
        guard body != SkillWriteRequest() else {
            dismiss()
            return
        }
        isSaving = true
        Task {
            if await onSave(body) { dismiss() }
            isSaving = false
        }
    }
}

/// Imports a skill from a GitHub repository or folder, ClawHub or skills.sh.
struct SkillImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var isImporting = false
    let store: SkillsStore
    let onImported: (Skill) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        "https://github.com/owner/repo/tree/main/skill", text: $url,
                        prompt: desktopPrompt(Text("https://github.com/owner/repo/tree/main/skill"))
                    ).promptField()
                        .entryKeyboard(.url)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("A GitHub repository or folder with a SKILL.md, a ClawHub page, or a skills.sh page.")
                }
            }
            .desktopForm()
            .navigationTitle("Import Skill")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isImporting {
                        ProgressView()
                    } else {
                        Button("Import") {
                            isImporting = true
                            Task {
                                if let skill = await store.importSkill(url: url) {
                                    onImported(skill)
                                    dismiss()
                                }
                                isImporting = false
                            }
                        }
                        .disabled(URL(string: url.trimmingCharacters(in: .whitespaces))?.host == nil)
                    }
                }
            }
        }
        .macSheetFrame()
    }
}
