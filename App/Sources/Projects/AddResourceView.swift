import MulticaKit
import SwiftUI

/// Adds a GitHub repository or a local folder on one of the workspace's
/// machines. The web picks folders through the desktop app; here the folder
/// is typed and its machine chosen from the registered runtimes.
struct AddResourceView: View {
    enum Kind: Hashable { case repository, folder }

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    let store: ProjectDetailStore
    let attachedURLs: Set<String>

    @State private var kind: Kind = .repository
    @State private var url = ""
    @State private var branch = ""
    @State private var machines: LoadState<[RuntimeMachine]> = .idle
    @State private var daemonID: String?
    @State private var path = ""
    @State private var label = ""
    @State private var executionMode: LocalDirectoryExecutionMode = .inPlace
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var trimmedURL: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedPath: String { path.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var repositoryProblem: String? {
        if !trimmedURL.isEmpty, attachedURLs.contains(trimmedURL) { return String(localized: "This repository is already added.") }
        return RepositoryProblem(url: url, branch: branch)?.message
    }

    private var pathProblem: String? {
        guard !trimmedPath.isEmpty else { return nil }
        let absolute = trimmedPath.hasPrefix("/") || trimmedPath.hasPrefix("~") || trimmedPath.dropFirst().hasPrefix(":\\")
        return absolute ? nil : String(localized: "Choose an absolute path.")
    }

    private var canAdd: Bool {
        switch kind {
        case .repository: !trimmedURL.isEmpty && repositoryProblem == nil
        case .folder: daemonID != nil && !trimmedPath.isEmpty && pathProblem == nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        Text("GitHub Repository").tag(Kind.repository)
                        Text("Local Folder").tag(Kind.folder)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                switch kind {
                case .repository: repositoryFields
                case .folder: folderFields
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .desktopForm()
            .navigationTitle("Add Resource")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Add", action: add).disabled(!canAdd)
                    }
                }
            }
            .task(id: kind) {
                if kind == .folder, machines.value == nil { await loadMachines() }
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var repositoryFields: some View {
        Section {
            TextField("https://github.com/org/repo", text: $url, prompt: desktopPrompt(Text("https://github.com/org/repo"))).promptField()
                .entryKeyboard(.url)
                .entryContent(.url)
                .textCapitalization(.never)
                .autocorrectionDisabled()
            TextField("Starting branch (optional)", text: $branch)
                .textCapitalization(.never)
                .autocorrectionDisabled()
        } footer: {
            if let repositoryProblem {
                Text(repositoryProblem).foregroundStyle(.red)
            } else {
                Text(
                    "Checked out by runs on any computer. Agent runs branch off the starting branch and open pull requests against it; leave it empty to use the default branch."
                )
            }
        }
    }

    @ViewBuilder
    private var folderFields: some View {
        Section {
            switch machines {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity)
            case .failed(let message):
                Text(message).foregroundStyle(.red)
                Button("Try Again") { Task { await loadMachines() } }
            case .loaded(let list) where list.isEmpty:
                Text("No machines with a local runtime are registered in this workspace.")
                    .foregroundStyle(.secondary)
            case .loaded(let list):
                Picker("Machine", selection: $daemonID) {
                    ForEach(list) { machine in
                        Text(machine.isOnline ? machine.title : String(localized: "\(machine.title) (offline)"))
                            .tag(Optional(machine.daemonID))
                    }
                }
            }
            TextField("/Users/you/src/project", text: $path)
                .textCapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            TextField("Name (optional)", text: $label)
        } header: {
            Text("Folder")
        } footer: {
            if let pathProblem {
                Text(pathProblem).foregroundStyle(.red)
            } else {
                Text("Runs on that machine use this folder instead of a fresh checkout.")
            }
        }
        Section {
            Picker("How runs use it", selection: $executionMode) {
                Text("Edit directly").tag(LocalDirectoryExecutionMode.inPlace)
                Text("Run in parallel").tag(LocalDirectoryExecutionMode.worktree)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("How runs use it")
        } footer: {
            Text(
                executionMode == .worktree
                    ? "Runs happen side by side without touching your working copy. Each hands back an agent/… branch to review and merge. The folder must be a git repository."
                    : "One run at a time. Changes land straight in this folder.")
        }
    }

    private func loadMachines() async {
        machines = .loading
        do {
            let list = RuntimeMachine.machines(from: try await session.api.runtimes())
            machines = .loaded(list)
            if daemonID == nil { daemonID = list.first?.daemonID }
        } catch {
            machines = .failed(error.userMessage)
        }
    }

    private func add() {
        let request: CreateProjectResourceRequest
        switch kind {
        case .repository:
            request = CreateProjectResourceRequest(resourceType: .githubRepo, resourceRef: .githubRepo(url: trimmedURL, branch: branch))
        case .folder:
            guard let daemonID else { return }
            request = CreateProjectResourceRequest(
                resourceType: .localDirectory,
                resourceRef: .localDirectory(path: trimmedPath, daemonID: daemonID, label: label, mode: executionMode),
                label: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? nil : label.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            if await store.addResource(request) {
                dismiss()
            } else {
                errorMessage = store.mutationError
                store.clearError()
            }
        }
    }
}
