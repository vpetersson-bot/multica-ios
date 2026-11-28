import AppIntents
import MulticaKit
import SwiftUI

// Shortcuts, Siri and Spotlight actions. The opening ones hand a link to
// the router; the counting ones answer from the widget snapshot, so they
// work without launching the app's UI.

struct OpenInboxIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Inbox"
    static let description = IntentDescription("Opens your Multica inbox.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.open(.inbox(workspaceSlug: nil))
        return .result()
    }
}

struct OpenMyIssuesIntent: AppIntent {
    static let title: LocalizedStringResource = "Open My Issues"
    static let description = IntentDescription("Shows the issues assigned to you.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.open(.myIssues(workspaceSlug: nil))
        return .result()
    }
}

struct OpenIssueIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Issue"
    static let description = IntentDescription("Opens an issue by its identifier, such as ACME-12.")
    static let openAppWhenRun = true

    @Parameter(title: "Identifier")
    var identifier: String

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$identifier)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        AppRouter.shared.open(.issue(workspaceSlug: nil, issue: trimmed))
        return .result()
    }
}

struct NewIssueIntent: AppIntent {
    static let title: LocalizedStringResource = "New Issue"
    static let description = IntentDescription("Starts a new issue in your current workspace.")
    static let openAppWhenRun = true

    @Parameter(title: "Title")
    var issueTitle: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.open(.newIssue(title: issueTitle))
        return .result()
    }
}

struct UnreadCountIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Unread Inbox Count"
    static let description = IntentDescription("Tells you how many inbox notifications are unread, as of the app's last refresh.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let snapshot = WidgetSnapshot.load(from: SharedDefaults.store) else {
            return .result(value: 0, dialog: "Open Multica and sign in first.")
        }
        let count = snapshot.inboxUnread.formatted()
        return .result(value: snapshot.inboxUnread, dialog: "You have \(count) unread notifications in \(snapshot.workspaceName).")
    }
}

struct OpenIssueCountIntent: AppIntent {
    static let title: LocalizedStringResource = "Get My Open Issues"
    static let description = IntentDescription("Tells you how many open issues are assigned to you, as of the app's last refresh.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let snapshot = WidgetSnapshot.load(from: SharedDefaults.store) else {
            return .result(value: 0, dialog: "Open Multica and sign in first.")
        }
        let count = snapshot.openIssueCount.formatted()
        return .result(value: snapshot.openIssueCount, dialog: "You have \(count) open issues in \(snapshot.workspaceName).")
    }
}

struct MulticaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenInboxIntent(),
            phrases: ["Open my \(.applicationName) inbox", "Show \(.applicationName) inbox"],
            shortTitle: "Inbox", systemImageName: "tray")
        AppShortcut(
            intent: OpenMyIssuesIntent(),
            phrases: ["Show my \(.applicationName) issues", "Open my issues in \(.applicationName)"],
            shortTitle: "My Issues", systemImageName: "person.crop.circle")
        AppShortcut(
            intent: NewIssueIntent(),
            phrases: ["New \(.applicationName) issue", "Create an issue in \(.applicationName)"],
            shortTitle: "New Issue", systemImageName: "square.and.pencil")
        AppShortcut(
            intent: UnreadCountIntent(),
            phrases: ["How many unread \(.applicationName) notifications do I have"],
            shortTitle: "Unread Count", systemImageName: "tray.full")
        AppShortcut(
            intent: OpenIssueCountIntent(),
            phrases: ["How many open \(.applicationName) issues do I have"],
            shortTitle: "Open Issues", systemImageName: "checklist")
    }
}
