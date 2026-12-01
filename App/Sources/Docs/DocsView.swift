import MulticaKit
import SwiftUI

struct DocRoute: Hashable {
    let id: String
}

/// The workspace knowledge base, opened from the Team tab: a folder at a
/// time, with server-side search across titles and content.
struct DocsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: DocsTreeStore?

    var body: some View {
        Group {
            if let store {
                // Docs is pushed from Team with a view-based link, and value-based
                // destinations declared inside such a view aren't visible to the
                // stack, so folders and docs push their views directly.
                DocsFolderView(folderID: nil, store: store)
            } else {
                ProgressView()
            }
        }
        .task {
            if store == nil { store = DocsTreeStore(api: session.api) }
            await store?.refresh()
        }
        .onRealtimeEvent(session) { event in
            await store?.apply(event)
        } onReconnect: {
            await store?.refresh()
        }
    }
}

/// One folder's subfolders and docs (the top level when `folderID` is nil).
struct DocsFolderView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let folderID: String?
    let store: DocsTreeStore

    @State private var search = ""
    @State private var hits: [DocSearchHit] = []
    @State private var naming: NamingPrompt?
    @State private var name = ""
    @State private var moving: MoveTarget?
    @State private var deleting: DeleteTarget?
    @State private var created: DocRoute?

    private var isRoot: Bool { folderID == nil }
    private var role: MemberRole? { directory.member(userID: session.user.id)?.role }
    private var canEdit: Bool { role != .guest }

    var body: some View {
        Group {
            if store.isUnavailable {
                ContentUnavailableView(
                    "Docs isn't available", systemImage: "doc.text",
                    description: Text("Docs is switched off on this server."))
            } else {
                LoadingContent(state: store.state, retry: store.refresh) { _ in
                    if isRoot, !search.isEmpty {
                        searchResults
                    } else {
                        list
                    }
                }
            }
        }
        .navigationTitle(isRoot ? String(localized: "Docs") : store.folder(id: folderID)?.title ?? String(localized: "Folder"))
        .toolbar {
            if canEdit, !store.isUnavailable {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New Doc", systemImage: "doc.badge.plus") { prompt(.newDoc) }
                        Button("New Folder", systemImage: "folder.badge.plus") { prompt(.newFolder) }
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                }
            }
        }
        .modifier(SearchableIfRoot(isRoot: isRoot, text: $search))
        .task(id: search) {
            guard isRoot, !search.isEmpty else {
                hits = []
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            hits = await store.search(search)
        }
        .refreshable { await store.refresh() }
        .alert(naming?.title ?? "", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button(naming?.action ?? "") { Task { await commitName() } }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .sheet(item: $moving) { target in
            DocMovePicker(store: store, target: target)
        }
        .confirmationDialog(
            deleting?.title ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { target in
            Button("Delete", role: .destructive) {
                Task {
                    switch target {
                    case .doc(let doc): await store.delete(doc: doc)
                    case .folder(let folder): await store.delete(folder: folder)
                    }
                }
            }
        } message: { target in
            if case .folder = target { Text("Only empty folders can be deleted.") }
        }
        .navigationDestination(item: $created) { route in DocView(docID: route.id, tree: store) }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    // MARK: Lists

    private var list: some View {
        let folders = store.folders(in: folderID)
        let docs = store.docs(in: folderID)
        return List {
            ForEach(folders) { folder in
                NavigationLink {
                    DocsFolderView(folderID: folder.id, store: store)
                } label: {
                    Label(folder.title, systemImage: "folder")
                }
                .swipeActions(edge: .trailing) { folderActions(folder) }
                .contextMenu {
                    if canEdit {
                        Button("Rename", systemImage: "pencil") { prompt(.rename(folder)) }
                    }
                    folderActions(folder)
                }
            }
            ForEach(docs) { doc in
                NavigationLink {
                    DocView(docID: doc.id, tree: store)
                } label: {
                    DocRow(doc: doc)
                }
                .swipeActions(edge: .trailing) { docActions(doc) }
                .contextMenu { docActions(doc) }
            }
        }
        .overlay {
            if folders.isEmpty, docs.isEmpty {
                ContentUnavailableView {
                    Label(isRoot ? "No docs yet" : "Empty folder", systemImage: isRoot ? "doc.text" : "folder")
                } description: {
                    Text("Docs hold Markdown pages your team and agents share.")
                } actions: {
                    if canEdit {
                        Button("New Doc") { prompt(.newDoc) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    private var searchResults: some View {
        List(hits) { hit in
            NavigationLink {
                DocView(docID: hit.id, tree: store)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.summary.title.isEmpty ? String(localized: "Untitled") : hit.summary.title)
                    if let snippet = hit.snippet, !snippet.isEmpty {
                        Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    let folders = store.ancestry(of: hit.summary.folderID).map(\.title)
                    if !folders.isEmpty {
                        Text(folders.joined(separator: " › ")).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .overlay {
            if hits.isEmpty { ContentUnavailableView.search(text: search) }
        }
    }

    @ViewBuilder
    private func folderActions(_ folder: DocFolder) -> some View {
        if canDelete(folder.createdByType, folder.createdByID) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = .folder(folder) }
        }
        if canEdit {
            Button("Move", systemImage: "folder") { moving = .folder(folder) }.tint(.indigo)
        }
    }

    @ViewBuilder
    private func docActions(_ doc: DocSummary) -> some View {
        if canDelete(doc.createdByType, doc.createdByID) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = .doc(doc) }
        }
        if canEdit {
            Button("Move", systemImage: "folder") { moving = .doc(doc) }.tint(.indigo)
        }
    }

    private func canDelete(_ type: ActorType, _ id: String) -> Bool {
        DocPermissions.canDelete(createdByType: type, createdByID: id, userID: session.user.id, role: role) {
            directory.agent(id: $0)?.ownerID
        }
    }

    // MARK: Naming

    private func prompt(_ prompt: NamingPrompt) {
        if case .rename(let folder) = prompt { name = folder.title } else { name = "" }
        naming = prompt
    }

    private func commitName() async {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let naming, !title.isEmpty else { return }
        switch naming {
        case .newDoc:
            if let doc = await store.createDoc(title: title, in: folderID) { created = DocRoute(id: doc.id) }
        case .newFolder:
            await store.createFolder(title: title, in: folderID)
        case .rename(let folder):
            await store.renameFolder(folder, to: title)
        }
    }
}

private enum NamingPrompt {
    case newDoc, newFolder
    case rename(DocFolder)

    var title: String {
        switch self {
        case .newDoc: String(localized: "New Doc")
        case .newFolder: String(localized: "New Folder")
        case .rename: String(localized: "Rename Folder")
        }
    }

    var action: String {
        switch self {
        case .rename: String(localized: "Rename")
        default: String(localized: "Create")
        }
    }
}

private enum DeleteTarget {
    case doc(DocSummary)
    case folder(DocFolder)

    var title: String {
        switch self {
        case .doc(let doc): String(localized: "Delete \(doc.title)?")
        case .folder(let folder): String(localized: "Delete \(folder.title)?")
        }
    }
}

enum MoveTarget: Identifiable {
    case doc(DocSummary)
    case folder(DocFolder)

    var id: String {
        switch self {
        case .doc(let doc): "doc-\(doc.id)"
        case .folder(let folder): "folder-\(folder.id)"
        }
    }
}

private struct SearchableIfRoot: ViewModifier {
    let isRoot: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if isRoot {
            content.searchable(text: $text, prompt: "Search docs")
        } else {
            content
        }
    }
}

struct DocRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let doc: DocSummary

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(doc.title.isEmpty ? String(localized: "Untitled") : doc.title)
                Text("\(directory.name(of: doc.updatedByType, id: doc.updatedByID)) · \(doc.updatedAt.relative)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "doc.text")
        }
    }
}

/// Choose a destination folder; a folder can't move into itself or below itself.
struct DocMovePicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: DocsTreeStore
    let target: MoveTarget

    private var currentParent: String? {
        switch target {
        case .doc(let doc): doc.folderID
        case .folder(let folder): folder.parentID
        }
    }

    private var excluded: String? {
        if case .folder(let folder) = target { return folder.id }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                row(nil, title: String(localized: "Docs (top level)"), depth: 0)
                ForEach(store.outline(excluding: excluded)) { entry in
                    row(entry.folder.id, title: entry.folder.title, depth: entry.depth + 1)
                }
            }
            .navigationTitle("Move To")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium, .large])
    }

    private func row(_ folderID: String?, title: String, depth: Int) -> some View {
        Button {
            Task {
                switch target {
                case .doc(let doc): await store.move(doc: doc, to: folderID)
                case .folder(let folder): await store.move(folder: folder, to: folderID)
                }
                dismiss()
            }
        } label: {
            HStack {
                Label(title, systemImage: folderID == nil ? "tray.full" : "folder")
                    .padding(.leading, CGFloat(depth) * 16)
                Spacer()
                if folderID == currentParent { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .foregroundStyle(.primary)
    }
}
