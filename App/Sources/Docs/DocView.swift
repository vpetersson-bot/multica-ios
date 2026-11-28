import MulticaKit
import SwiftUI

/// A doc, rendered. Edit switches to a plain Markdown editor with a
/// formatting bar; Done saves on top of the revision the edit started from.
struct DocView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    let docID: String
    let tree: DocsTreeStore
    @State private var store: DocStore?
    @State private var showHistory = false
    @State private var moving: MoveTarget?
    @State private var confirmDelete = false
    @State private var confirmDiscard = false

    private var role: MemberRole? { directory.member(userID: session.user.id)?.role }

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.doc, retry: store.refresh) { doc in
                    content(store, doc)
                }
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if store == nil {
                let tree = tree
                let id = docID
                store = DocStore(api: session.api, docID: docID) { summary in
                    if let summary { tree.docChanged(summary) } else { tree.docDeleted(id: id) }
                }
            }
            await store?.refresh()
        }
        .onRealtimeEvent(session) { event in
            await store?.apply(event)
        } onReconnect: {
            if store?.isEditing == false { await store?.refresh() }
        }
        .onChange(of: store?.isDeleted) { _, deleted in
            if deleted == true { dismiss() }
        }
    }

    @ViewBuilder
    private func content(_ store: DocStore, _ doc: Doc) -> some View {
        Group {
            if store.isEditing {
                DocEditor(store: store)
            } else {
                reader(doc)
            }
        }
        .navigationTitle(store.isEditing ? String(localized: "Editing") : doc.title)
        .navigationBarBackButtonHidden(store.isEditing)
        .toolbar { toolbar(store, doc) }
        .sheet(isPresented: $showHistory) {
            DocHistoryView(doc: store, api: session.api)
        }
        .sheet(item: $moving) { target in DocMovePicker(store: tree, target: target) }
        .confirmationDialog("Delete \(doc.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Doc", role: .destructive) { Task { await store.delete() } }
        } message: {
            Text("Its version history is deleted too.")
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { store.cancelEditing() }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func reader(_ doc: Doc) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let folders = tree.ancestry(of: doc.summary.folderID).map(\.title)
                if !folders.isEmpty {
                    Text(folders.joined(separator: " › ")).font(.footnote).foregroundStyle(.secondary)
                }
                Text(doc.title.isEmpty ? String(localized: "Untitled") : doc.title)
                    .font(.largeTitle.bold())
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    ActorLabel(type: doc.summary.updatedByType, id: doc.summary.updatedByID, size: 16)
                    Text("· \(doc.summary.updatedAt.relative) · Version \(doc.summary.versionCount)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Divider()
                if doc.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("This doc is empty.").foregroundStyle(.secondary)
                } else {
                    MarkdownText(source: doc.content)
                }
            }
            .padding()
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store?.refresh() }
    }

    @ToolbarContentBuilder
    private func toolbar(_ store: DocStore, _ doc: Doc) -> some ToolbarContent {
        if store.isEditing {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if store.hasUnsavedChanges { confirmDiscard = true } else { store.cancelEditing() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if store.saveState == .saving {
                    ProgressView()
                } else {
                    Button("Done") { Task { await store.save() } }
                        .disabled(store.saveState == .conflict)
                }
            }
        } else if role != .guest {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { store.beginEditing() }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("History", systemImage: "clock.arrow.circlepath") { showHistory = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Move", systemImage: "folder") { moving = .doc(doc.summary) }
            }
            ToolbarItem(placement: .secondaryAction) {
                ShareLink(item: doc.content, subject: Text(doc.title), preview: SharePreview(doc.title))
            }
            if canDelete(doc) {
                ToolbarItem(placement: .secondaryAction) {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
        }
    }

    private func canDelete(_ doc: Doc) -> Bool {
        DocPermissions.canDelete(
            createdByType: doc.summary.createdByType, createdByID: doc.summary.createdByID, userID: session.user.id, role: role
        ) { directory.agent(id: $0)?.ownerID }
    }
}

/// Title field and Markdown body, a formatting bar above the keyboard, and
/// banners for a save conflict or a newer revision saved elsewhere.
struct DocEditor: View {
    @Bindable var store: DocStore
    @State private var selection: TextSelection?
    @FocusState private var bodyFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            banner
            TextField("Title", text: $store.draftTitle, axis: .vertical)
                .font(.title.bold())
                .padding(.horizontal)
                .padding(.top, 12)
            TextEditor(text: $store.draftContent, selection: $selection)
                .font(.body.monospaced())
                .focused($bodyFocused)
                .padding(.horizontal, 12)
                .accessibilityIdentifier("doc-editor")
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if bodyFocused { formattingBar }
            }
        }
    }

    @ViewBuilder
    private var banner: some View {
        switch store.saveState {
        case .conflict:
            VStack(alignment: .leading, spacing: 8) {
                Label("Someone saved this doc while you were editing.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                HStack {
                    Button("Keep Mine") { Task { await store.overwrite() } }
                        .buttonStyle(.borderedProminent)
                    Button("Use Theirs") { Task { await store.discardDraftAndReload() } }
                        .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.orange.opacity(0.12))
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon")
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.red.opacity(0.1))
        default:
            if store.hasRemoteChanges {
                Label("A newer version was saved elsewhere. Saving asks before replacing it.", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.fill.tertiary)
            }
        }
    }

    private var formattingBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                Button("Heading", systemImage: "number") { prefixLines("## ") }
                Button("Bold", systemImage: "bold") { wrap("**", "**") }
                Button("Italic", systemImage: "italic") { wrap("_", "_") }
                Button("Code", systemImage: "chevron.left.forwardslash.chevron.right") { wrap("`", "`") }
                Button("List", systemImage: "list.bullet") { prefixLines("- ") }
                Button("Numbered List", systemImage: "list.number") { prefixLines("1. ") }
                Button("Checklist", systemImage: "checklist") { prefixLines("- [ ] ") }
                Button("Quote", systemImage: "text.quote") { prefixLines("> ") }
                Button("Link", systemImage: "link") { wrap("[", "](https://)") }
            }
            .labelStyle(.iconOnly)
        }
    }

    // MARK: Editing helpers

    /// The selected range, or the end of the text when there is none.
    private var selectedRange: Range<String.Index> {
        let text = store.draftContent
        if let selection, case .selection(let range) = selection.indices,
            range.lowerBound >= text.startIndex, range.upperBound <= text.endIndex
        {
            return range
        }
        return text.endIndex..<text.endIndex
    }

    private func wrap(_ prefix: String, _ suffix: String) {
        let result = MarkdownEditing.wrap(store.draftContent, range: selectedRange, prefix: prefix, suffix: suffix)
        apply(result)
    }

    private func prefixLines(_ marker: String) {
        let result = MarkdownEditing.prefixLines(store.draftContent, range: selectedRange, marker: marker)
        apply(result)
    }

    private func apply(_ result: MarkdownEditing.Result) {
        store.draftContent = result.text
        let text = result.text
        let lower = text.index(text.startIndex, offsetBy: result.selection.lowerBound)
        let upper = text.index(text.startIndex, offsetBy: result.selection.upperBound)
        selection = TextSelection(range: lower..<upper)
    }
}
