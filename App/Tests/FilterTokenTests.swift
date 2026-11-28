import Foundation
import MulticaKit
import Testing

@testable import Multica

@MainActor
@Suite("Filter tokens")
struct FilterTokenTests {
    let directory = WorkspaceDirectory(
        api: APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)), workspaceID: "ws-1")

    @Test func everyActiveFilterBecomesARemovableToken() {
        var filters = IssueFilters()
        filters.statuses = [.todo, .done]
        filters.priorities = [.urgent]
        filters.includeNoAssignee = true
        filters.dueDates = [.overdue]
        filters.agentRunning = true
        filters.negated = [.priority]

        let tokens = FilterToken.tokens(for: filters, directory: directory)
        #expect(tokens.count == 6)
        #expect(tokens.contains { $0.title == "Not Urgent" })

        // Removing the "Done" token leaves every other filter alone.
        var edited = filters
        tokens.first { $0.value == .status(.done) }?.remove(from: &edited)
        #expect(edited.statuses == [.todo])
        #expect(edited.priorities == [.urgent])
        for token in tokens { token.remove(from: &edited) }
        #expect(edited.isEmpty)
    }

    @Test func sortTitlesCoverTheWebMenu() {
        #expect(IssueSortField.allCases.allSatisfy { !$0.displayName.isEmpty && $0.displayName != $0.rawValue })
    }
}
