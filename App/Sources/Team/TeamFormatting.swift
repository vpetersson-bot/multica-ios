import Foundation
import MulticaKit
import SwiftUI

/// Number and date formatting shared by the Team screens.
enum TeamFormat {
    /// "1.2M", "34K", "980".
    static func tokens(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }

    /// "$12.34"; sub-cent amounts as "<$0.01".
    static func cost(_ amount: Double) -> String {
        if amount > 0 && amount < 0.01 { return "<$0.01" }
        return amount.formatted(.currency(code: "USD").precision(.fractionLength(2)))
    }

    /// "3h 12m", "4m 05s".
    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }

    private static let dayParser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// A `yyyy-MM-dd` usage key as a date in the current calendar.
    static func day(_ key: String) -> Date { dayParser.date(from: key) ?? .distantPast }

    static func windowTitle(_ window: UsageWindow) -> String {
        switch window {
        case .week: String(localized: "7 days")
        case .month: String(localized: "30 days")
        case .quarter: String(localized: "90 days")
        }
    }

    static func accessTitle(_ access: AgentAccess) -> String {
        switch access {
        case .private: String(localized: "Only me")
        case .workspace: String(localized: "Everyone in the workspace")
        case .members: String(localized: "Specific members")
        }
    }

    static func roleTitle(_ role: MemberRole) -> String {
        switch role {
        case .owner: String(localized: "Owner")
        case .admin: String(localized: "Admin")
        case .guest: String(localized: "Guest")
        default: String(localized: "Member")
        }
    }

    /// Failure reasons as the web dashboard labels them; unknown ones are prettified.
    static func failureReason(_ reason: String) -> String {
        switch reason {
        case "timeout": String(localized: "Timed out")
        case "runtime_offline": String(localized: "Runtime offline")
        case "runtime_access_revoked": String(localized: "Runtime access revoked")
        case "runtime_reconnect_timeout": String(localized: "Runtime didn't reconnect")
        case "manual": String(localized: "Stopped")
        case "unclassified": String(localized: "Unclassified")
        default:
            reason.replacingOccurrences(of: "agent_error.", with: "").replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

/// The current person's Team permissions.
extension WorkspaceSession {
    @MainActor
    func teamPermissions(_ directory: WorkspaceDirectory) -> TeamPermissions {
        TeamPermissions(userID: user.id, role: directory.member(userID: user.id)?.role)
    }
}

/// A runtime's liveness as a colored dot.
struct RuntimeStatusDot: View {
    let isOnline: Bool

    var body: some View {
        Circle()
            .fill(isOnline ? Color.green : Color.gray)
            .frame(width: 8, height: 8)
            .accessibilityLabel(isOnline ? Text("Online") : Text("Offline"))
    }
}

/// A full-screen editor for long text such as instructions or a skill body.
struct LongTextEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isSaving = false
    let title: String
    var footer: String?
    let onSave: (String) async -> Bool

    init(title: String, text: String, footer: String? = nil, onSave: @escaping (String) async -> Bool) {
        self.title = title
        self.footer = footer
        self.onSave = onSave
        _text = State(initialValue: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextEditor(text: $text)
                .font(.body.monospaced())
                .padding(.horizontal)
                .accessibilityIdentifier("long-text-editor")
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    isSaving = true
                    Task {
                        if await onSave(text) { dismiss() }
                        isSaving = false
                    }
                }
                .disabled(isSaving)
            }
        }
    }
}
