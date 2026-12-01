import MulticaKit
import SwiftUI

/// Joining a workspace from an email invitation or an invite link, either
/// opened as a link or pasted in.
struct JoinWorkspaceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var resolved: DeepLink?
    @State private var preview: ShareLinkPreview?
    @State private var invitation: MyInvitation?
    @State private var isLoading = false
    @State private var isJoining = false
    @State private var errorMessage: String?

    /// nil asks for a link or code first.
    var link: DeepLink?

    var body: some View {
        NavigationStack {
            Form {
                if resolved == nil {
                    entrySection
                } else if isLoading {
                    Section {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                } else if let preview {
                    workspaceSection(name: preview.workspaceName, by: preview.creatorName, role: preview.role)
                    Section {
                        joinButton(String(localized: "Join \(preview.workspaceName)")) {
                            guard case .joinLink(let code) = resolved else { return }
                            try await model.joinShareLink(code: code)
                        }
                    }
                } else if let invitation {
                    workspaceSection(name: invitation.workspaceName ?? "", by: invitation.inviterName, role: invitation.role)
                    if invitation.isOpen() {
                        Section {
                            joinButton(String(localized: "Accept Invitation")) { try await model.accept(invitation) }
                            Button("Decline", role: .destructive) {
                                Task {
                                    do {
                                        try await model.decline(invitation)
                                        dismiss()
                                    } catch {
                                        errorMessage = error.userMessage
                                    }
                                }
                            }
                        }
                    } else {
                        Section {
                            Label("This invitation is no longer open.", systemImage: "clock.badge.xmark")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .desktopForm(maximumWidth: 400)
            .navigationTitle("Join Workspace")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .disabled(isJoining)
            .task {
                if let link, resolved == nil { await resolve(link) }
            }
        }
        .macSheetFrame()
    }

    private var entrySection: some View {
        Section {
            TextField("Invite link or code", text: $input, prompt: desktopPrompt(Text("Invite link or code")))
                .promptField()
                .textCapitalization(.never)
                .autocorrectionDisabled()
                .entryKeyboard(.url)
                .submitLabel(.continue)
                .onSubmit(continueWithInput)
            Button("Continue", action: continueWithInput)
                .onboardingAction()
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
        } footer: {
            Text("Paste the invite link a workspace admin shared with you, or the link from your invitation email.")
        }
    }

    private func workspaceSection(name: String, by inviter: String?, role: MemberRole) -> some View {
        Section {
            HStack(spacing: 12) {
                Avatar(name: name, isAgent: true, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.headline)
                    if let inviter, !inviter.isEmpty {
                        Text("Invited by \(inviter)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            LabeledContent("Role", value: role.rawValue.capitalized)
        }
    }

    private func joinButton(_ title: String, action: @escaping @MainActor () async throws -> Void) -> some View {
        Button {
            isJoining = true
            errorMessage = nil
            Task {
                defer { isJoining = false }
                do {
                    try await action()
                    dismiss()
                } catch {
                    errorMessage = error.userMessage
                }
            }
        } label: {
            HStack {
                Spacer()
                if isJoining { ProgressView() } else { Text(title).bold() }
                Spacer()
            }
        }
        .onboardingAction()
    }

    private func continueWithInput() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let link = URL(string: text).flatMap(DeepLink.init(url:)) ?? .joinLink(code: text)
        guard link.isJoin else {
            errorMessage = String(localized: "That isn't an invite link.")
            return
        }
        Task { await resolve(link) }
    }

    private func resolve(_ link: DeepLink) async {
        resolved = link
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            switch link {
            case .joinLink(let code): preview = try await model.previewShareLink(code: code)
            case .invitation(let id): invitation = try await model.invitation(id: id)
            default: break
            }
        } catch APIError.http(status: 404, _) {
            resolved = nil
            errorMessage = String(localized: "This invite has expired or was revoked. Ask for a new one.")
        } catch {
            resolved = nil
            errorMessage = error.userMessage
        }
    }
}
