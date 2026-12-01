import MulticaKit
import SwiftUI

/// Name, URL and issue prefix for a new workspace, checked as the server
/// checks them. The URL follows the name and the prefix follows the URL
/// until someone edits them, as on the web.
struct CreateWorkspaceForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.multicaServer) private var server
    @State private var name = ""
    @State private var slug = ""
    @State private var prefix = ""
    @State private var slugEdited = false
    @State private var prefixEdited = false
    @State private var isSaving = false
    @State private var serverError: String?
    @FocusState private var nameFocused: Bool

    var onCreated: () -> Void = {}

    private var slugProblem: LocalizedStringKey? {
        if slug.isEmpty { return nil }
        if !WorkspaceSlug.isValid(slug) { return "Use lowercase letters, numbers and single hyphens." }
        if WorkspaceSlug.isReserved(slug) { return "This URL is reserved. Choose another." }
        return nil
    }

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !slug.isEmpty && slugProblem == nil && !isSaving
    }

    private var effectivePrefix: String { prefix.isEmpty ? WorkspaceSlug.defaultIssuePrefix(for: slug) : prefix }

    var body: some View {
        Section {
            TextField("Workspace name", text: $name, prompt: desktopPrompt(Text("Workspace name")))
                .promptField()
                .textContentType(.organizationName)
                .focused($nameFocused)
                .onChange(of: name) { _, newValue in
                    if !slugEdited { applySlug(WorkspaceSlug.suggestion(from: newValue)) }
                }
        } header: {
            Text("Name")
        }

        Section {
            HStack(spacing: 2) {
                Text(verbatim: (server.webURL.host() ?? "multica.ai") + "/")
                    .foregroundStyle(.secondary)
                // Typing here stops the URL from following the name.
                TextField(
                    "acme",
                    text: Binding(
                        get: { slug },
                        set: {
                            slugEdited = true
                            applySlug($0.lowercased())
                        }),
                    prompt: desktopPrompt(Text("acme"))
                )
                .textCapitalization(.never)
                .promptField()
                .autocorrectionDisabled()
            }
            .font(.body.monospaced())
        } header: {
            Text("URL")
        } footer: {
            if let serverError {
                Text(serverError).foregroundStyle(.red)
            } else if let slugProblem {
                Text(slugProblem).foregroundStyle(.red)
            }
        }

        Section {
            // Empty follows the URL; anything typed is kept.
            TextField(
                text: Binding(
                    get: { prefix },
                    set: {
                        prefix = WorkspaceSlug.sanitizedIssuePrefix($0)
                        prefixEdited = !prefix.isEmpty
                    }),
                prompt: desktopPrompt(
                    Text(
                        verbatim: WorkspaceSlug.defaultIssuePrefix(for: slug).isEmpty ? "ACME" : WorkspaceSlug.defaultIssuePrefix(for: slug)
                    ))
            ) {
                Text(verbatim: WorkspaceSlug.defaultIssuePrefix(for: slug).isEmpty ? "ACME" : WorkspaceSlug.defaultIssuePrefix(for: slug))
            }
            .textCapitalization(.characters)
            .promptField()
            .autocorrectionDisabled()
            .font(.body.monospaced())
        } header: {
            Text("Issue Prefix")
        } footer: {
            if !effectivePrefix.isEmpty {
                Text("Issues will be numbered \(effectivePrefix)-1, \(effectivePrefix)-2 and so on.")
            }
        }

        Section {
            Button(action: create) {
                HStack {
                    Spacer()
                    if isSaving { ProgressView() } else { Text("Create Workspace").bold() }
                    Spacer()
                }
            }
            .disabled(!canCreate)
            .onboardingAction()
        }
        .onAppear { nameFocused = true }
    }

    private func applySlug(_ value: String) {
        slug = value
        serverError = nil
        if !prefixEdited { prefix = "" }
    }

    private func create() {
        guard canCreate else { return }
        isSaving = true
        serverError = nil
        Task {
            defer { isSaving = false }
            do {
                try await model.createWorkspace(name: name, slug: slug, issuePrefix: prefix.isEmpty ? nil : prefix)
                onCreated()
            } catch APIError.http(status: 409, _) {
                serverError = String(localized: "That URL is taken. Choose another.")
            } catch {
                serverError = error.userMessage
            }
        }
    }
}

/// Creating a workspace from inside the app (account menu, workspace list).
struct CreateWorkspaceView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                CreateWorkspaceForm { dismiss() }
            }
            .desktopForm(maximumWidth: 400)
            .navigationTitle("New Workspace")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .macSheetFrame()
    }
}
