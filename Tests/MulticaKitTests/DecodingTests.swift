import Foundation
import Testing

@testable import MulticaKit

@Suite("Decoding server payloads")
struct DecodingTests {
    @Test func issueDecodesAllFieldsAndIgnoresUnknownOnes() throws {
        let issue = try Fixture.decode(MulticaKit.Issue.self, from: "issue")
        #expect(issue.identifier == "ACME-42")
        #expect(issue.status == .inProgress)
        #expect(issue.statusCategory == .started)
        #expect(issue.priority == .high)
        #expect(issue.assignee == ActorRef(type: .agent, id: "agent-1"))
        #expect(issue.position == 1024.5)
        #expect(issue.dueDate == "2026-12-01")
        #expect(issue.labels.map(\.name) == ["ios"])
        #expect(issue.blockedBy.first?.closed == true)
        #expect(issue.metadata["estimate"] == .number(3))
        #expect(issue.revision == 7)
    }

    @Test func fractionalAndWholeSecondTimestampsBothParse() throws {
        let issue = try Fixture.decode(MulticaKit.Issue.self, from: "issue")
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: issue.createdAt)
        #expect(components.year == 2026)
        #expect(components.hour == 8)
        #expect(components.second == 55)
        #expect(issue.lastActivityAt != nil)
    }

    @Test func customStatusesAndPrioritiesSurvive() throws {
        let json =
            #"{"id":"1","title":"x","status":"qa_signoff","priority":"p0","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}"#
        let issue = try JSONDecoder.multica.decode(MulticaKit.Issue.self, from: Data(json.utf8))
        #expect(issue.status.rawValue == "qa_signoff")
        #expect(issue.priority.rawValue == "p0")
        #expect(issue.priority.rank > IssuePriority.none.rank)
        #expect(issue.labels.isEmpty)
    }

    @Test func inboxToleratesNewTypesNullsAndNonStringDetails() throws {
        let items = try Fixture.decode([InboxItem].self, from: "inbox")
        #expect(items.count == 3)
        #expect(items[0].details["count"] == "2")
        #expect(items[1].type.rawValue == "brand_new_type_from_the_future")
        #expect(items[1].actorType == nil)
        #expect(items[1].details.isEmpty)
    }

    @Test func timelineSeparatesActivityCommentsAndReplies() throws {
        let entries = try Fixture.decode([TimelineEntry].self, from: "timeline")
        #expect(entries.map(\.kind) == [.activity, .comment, .comment, .activity])
        #expect(entries[2].parentID == "c-1")
        #expect(entries[2].reactions.first?.emoji == "👍")
        #expect(entries[2].attachments.first?.isImage == true)
        #expect(entries[3].details["to"] == .string("in_progress"))
    }

    @Test func workspacesDecode() throws {
        let workspaces = try Fixture.decode([Workspace].self, from: "workspaces")
        #expect(workspaces.map(\.slug) == ["acme", "side"])
        #expect(workspaces[1].issuePrefix == "SIDE")
    }
}

@Suite("Encoding request bodies")
struct EncodingTests {
    private func json(_ value: some Encodable) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder.multica.encode(value))
    }

    @Test func updateOmitsUnchangedFieldsAndSendsNullToClear() throws {
        var request = UpdateIssueRequest(status: .done)
        request.assignee = .clear
        request.dueDate = .set("2026-12-24")
        let body = try json(request)
        #expect(body["status"] == .string("done"))
        #expect(body["assignee_type"] == .null)
        #expect(body["assignee_id"] == .null)
        #expect(body["due_date"] == .string("2026-12-24"))
        #expect(body["project_id"] == nil)
        #expect(body["title"] == nil)
    }

    @Test func updateSetsAssigneeTypeAndID() throws {
        var request = UpdateIssueRequest()
        request.assignee = .set(ActorRef(type: .agent, id: "agent-1"))
        let body = try json(request)
        #expect(body["assignee_type"] == .string("agent"))
        #expect(body["assignee_id"] == .string("agent-1"))
        #expect(body.count == 2)
    }

    @Test func createIssueUsesSnakeCaseKeys() throws {
        let body = try json(
            CreateIssueRequest(title: "New", priority: .urgent, assignee: ActorRef(type: .member, id: "u1"), projectID: "p1"))
        #expect(body["title"] == .string("New"))
        #expect(body["assignee_type"] == .string("member"))
        #expect(body["project_id"] == .string("p1"))
        #expect(body["description"] == nil)
    }
}
