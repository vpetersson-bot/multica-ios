import MulticaKit
import SwiftUI

/// First run for someone with no workspace yet: a few optional questions,
/// then pending invitations, an invite link, or a new workspace. Mirrors the
/// web onboarding (about you → workspace); the runtime step is left to a
/// computer, since agents run there.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [Step] = []

    enum Step: Hashable { case workspace }

    var body: some View {
        NavigationStack(path: $path) {
            AboutYouStep { path.append(.workspace) }
                .navigationDestination(for: Step.self) { _ in
                    WorkspaceStep()
                }
        }
    }
}

private struct AboutYouStep: View {
    @Environment(AppModel.self) private var model
    @State private var answers = OnboardingQuestionnaire()
    let onContinue: () -> Void

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Welcome to Multica")
                        .font(.largeTitle.bold())
                    Text("Tell us a little about yourself. Every question is optional.")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)

            Section("What do you do?") {
                Picker("Role", selection: $answers.role) {
                    Text("Prefer not to say").tag(String?.none)
                    ForEach(OnboardingQuestionnaire.roles, id: \.self) { role in
                        Text(OnboardingLabels.role(role)).tag(String?.some(role))
                    }
                }
            }

            Section("What will you use Multica for?") {
                ForEach(OnboardingQuestionnaire.useCases, id: \.self) { useCase in
                    MultiSelectRow(title: OnboardingLabels.useCase(useCase), isOn: answers.useCase.contains(useCase)) {
                        answers.useCase.toggle(useCase)
                    }
                }
            }

            Section("How did you hear about us?") {
                ForEach(OnboardingQuestionnaire.sources, id: \.self) { source in
                    MultiSelectRow(title: OnboardingLabels.source(source), isOn: answers.source.contains(source)) {
                        answers.source.toggle(source)
                    }
                }
            }
        }
        .desktopForm(maximumWidth: 400)
        .navigationTitle("About You")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Sign Out") { Task { await model.signOut() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Continue") {
                    Task { await model.saveQuestionnaire(answers) }
                    onContinue()
                }
                .onboardingAction()
            }
            ToolbarItem(placement: .bottomToolbar) {
                Button("Skip") { onContinue() }
            }
        }
    }
}

private struct WorkspaceStep: View {
    @Environment(AppModel.self) private var model
    @State private var invitations: [MyInvitation] = []
    @State private var showJoin = false
    @State private var working: String?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Text("Workspaces hold your team's issues, projects and agents.")
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)

            if !invitations.isEmpty {
                Section("Invitations") {
                    ForEach(invitations) { invitation in
                        PendingInvitationRow(invitation: invitation, isWorking: working == invitation.id) {
                            respond { try await model.accept(invitation) }
                        } decline: {
                            respond {
                                try await model.decline(invitation)
                                invitations.removeAll { $0.id == invitation.id }
                            }
                        }
                    }
                }
            }

            Section {
                Button("Join with an Invite Link", systemImage: "link") { showJoin = true }
            }

            if model.serverInfo?.workspaceCreationDisabled != true {
                CreateWorkspaceForm()
            } else {
                Section {
                    Text("This server only lets administrators create workspaces. Ask yours for an invitation.")
                        .foregroundStyle(.secondary)
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                }
            }
        }
        .desktopForm(maximumWidth: 400)
        .navigationTitle("Your Workspace")
        .sheet(isPresented: $showJoin) { JoinWorkspaceView() }
        .task { await loadInvitations() }
        .refreshable { await loadInvitations() }
    }

    private func loadInvitations() async {
        invitations = (try? await model.myInvitations()) ?? invitations
    }

    private func respond(_ action: @escaping @MainActor () async throws -> Void) {
        errorMessage = nil
        Task {
            do { try await action() } catch { errorMessage = error.userMessage }
        }
    }
}

/// A pending invitation with Accept and Decline.
struct PendingInvitationRow: View {
    let invitation: MyInvitation
    var isWorking = false
    let accept: () -> Void
    let decline: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: invitation.workspaceName ?? "", isAgent: true, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(invitation.workspaceName ?? String(localized: "A workspace")).font(.headline)
                if let inviter = invitation.inviterName, !inviter.isEmpty {
                    Text("From \(inviter)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isWorking {
                ProgressView()
            } else {
                Button("Decline", role: .destructive, action: decline)
                    .buttonStyle(.borderless)
                Button("Accept", action: accept)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct MultiSelectRow: View {
    let title: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension Array where Element: Equatable {
    fileprivate mutating func toggle(_ element: Element) {
        if let index = firstIndex(of: element) { remove(at: index) } else { append(element) }
    }
}

/// Display names for the questionnaire's server values.
enum OnboardingLabels {
    static func role(_ value: String) -> String {
        switch value {
        case "engineer": String(localized: "Engineer")
        case "product": String(localized: "Product manager")
        case "designer": String(localized: "Designer")
        case "founder": String(localized: "Founder")
        case "marketing": String(localized: "Marketing")
        case "writer": String(localized: "Writer")
        case "research": String(localized: "Researcher")
        case "ops": String(localized: "Operations")
        case "student": String(localized: "Student")
        default: String(localized: "Something else")
        }
    }

    static func useCase(_ value: String) -> String {
        switch value {
        case "ship_code": String(localized: "Ship code with agents")
        case "manage_team": String(localized: "Run a team")
        case "personal_tasks": String(localized: "Personal tasks")
        case "plan_research": String(localized: "Plan and research")
        case "write_publish": String(localized: "Write and publish")
        case "automate_ops": String(localized: "Automate operations")
        case "evaluate": String(localized: "Just evaluating")
        default: String(localized: "Something else")
        }
    }

    static func source(_ value: String) -> String {
        switch value {
        case "friends_colleagues": String(localized: "Friends or colleagues")
        case "search": String(localized: "Search engine")
        case "social_x": String(localized: "X (Twitter)")
        case "social_linkedin": String(localized: "LinkedIn")
        case "social_youtube": String(localized: "YouTube")
        case "social_github": String(localized: "GitHub")
        case "social_other": String(localized: "Other social media")
        case "blog_newsletter": String(localized: "Blog or newsletter")
        case "ai_assistant": String(localized: "An AI assistant")
        case "from_work": String(localized: "At work")
        case "event_conference": String(localized: "Event or conference")
        case "dont_remember": String(localized: "Don't remember")
        default: String(localized: "Somewhere else")
        }
    }
}
