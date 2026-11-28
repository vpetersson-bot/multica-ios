import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private func client(_ transport: MockTransport) -> APIClient {
    APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.test")!), transport: transport)
}

private func member(_ id: String, _ role: MemberRole, user: String? = nil) -> Member {
    Member(id: "m-\(id)", workspaceID: "ws", userID: user ?? id, role: role, name: id, email: "\(id)@x")
}

@Suite("Settings pages and permissions")
struct SettingsCatalogTests {
    @Test func guestsSeePersonalPagesOnly() {
        #expect(SettingsPage.visible(for: .guest).allSatisfy { $0.group == .personal })
        #expect(SettingsPage.visible(for: .member).contains(.members))
    }

    @Test func membersSeeAdminPagesReadOnly() {
        #expect(SettingsPage.canEdit(.labels, role: .member))
        #expect(!SettingsPage.canEdit(.members, role: .member))
        #expect(!SettingsPage.canEdit(.properties, role: .member))
        #expect(SettingsPage.canEdit(.properties, role: .admin))
        #expect(!SettingsPage.canEdit(.labels, role: .guest))
        #expect(SettingsPage.canEdit(.tokens, role: .guest))
    }

    @Test func soleOwnerCannotLeave() {
        let solo = WorkspacePermissions(members: [member("a", .owner), member("b", .member)], userID: "a")
        #expect(!solo.canLeave)
        #expect(solo.canDeleteWorkspace)
        let shared = WorkspacePermissions(members: [member("a", .owner), member("b", .owner)], userID: "a")
        #expect(shared.canLeave)
        #expect(WorkspacePermissions(members: [member("a", .owner), member("b", .member)], userID: "b").canLeave)
    }

    @Test func adminsCannotTouchOwnersOrThemselves() {
        let members = [member("o", .owner), member("a", .admin), member("m", .member)]
        let admin = WorkspacePermissions(members: members, userID: "a")
        #expect(!admin.canEdit(members[0], selfUserID: "a"))
        #expect(!admin.canEdit(members[1], selfUserID: "a"))
        #expect(admin.canEdit(members[2], selfUserID: "a"))
        #expect(!admin.assignableRoles(for: members[2]).contains(.owner))
        #expect(!admin.canDeleteWorkspace)

        let owner = WorkspacePermissions(members: members, userID: "o")
        #expect(owner.assignableRoles(for: members[2]).first == .owner)
        #expect(!owner.canChangeRole(of: members[0], to: .admin))
        #expect(!owner.assignableRoles(for: member("g", .guest)).contains(.owner))
    }
}

@Suite("Settings models")
struct SettingsModelTests {
    @Test func issuePrefixIsNormalised() {
        #expect(WorkspaceSettings.normalizedIssuePrefix("ac-me 12") == "ACME12")
        #expect(WorkspaceSettings.normalizedIssuePrefix("abcdefghijklmn") == "ABCDEFGHIJ")
    }

    @Test func workspaceChangesSendOnlyEditedFields() {
        let original = WorkspaceSettings(id: "w", name: "Acme", slug: "acme", description: "Old", issuePrefix: "AC")
        var edited = original
        edited.description = "New"
        edited.name = "  "
        #expect(original.changes(to: edited) == UpdateWorkspaceRequest(description: "New"))
        #expect(original.changes(to: original).isEmpty)
    }

    @Test func settingsFlagsAndMergeStatus() throws {
        let json = #"""
            {"id":"w","name":"A","slug":"a","issue_prefix":"A","settings":{"github_enabled":false,"co_authored_by_enabled":true,"pr_auto_complete_enabled":false},
             "repos":[{"url":"https://github.com/acme/app"}]}
            """#
        let workspace = try JSONDecoder.multica.decode(WorkspaceSettings.self, from: Data(json.utf8))
        #expect(!workspace.flag("github_enabled"))
        #expect(workspace.flag("github_pr_sidebar_enabled"))
        #expect(workspace.prMergeStatus == "none")
        #expect(workspace.repos.count == 1)
        let merged = workspace.settings(setting: "pr_merge_status", to: .string("In_Review "))
        #expect(merged["github_enabled"] == .bool(false))
        var updated = workspace
        updated.settings = merged
        #expect(updated.prMergeStatus == "in_review")
        updated.settings = [:]
        #expect(updated.prMergeStatus == "done")
    }

    @Test func repositoryIdentityIgnoresSchemeSuffixAndCase() {
        let identity = WorkspaceRepo.identity("https://GitHub.com/acme/app.git/")
        #expect(identity == "github.com/acme/app")
        #expect(WorkspaceRepo.identity("git@github.com:acme/app.git") == identity)
        #expect(WorkspaceRepo.identity("ssh://git@github.com:22/acme/app") == identity)
        #expect(WorkspaceRepo.identity("https://git.example.com:8443/Team/App") == "git.example.com:8443/Team/App")
        #expect(WorkspaceRepo(url: "git@github.com:a/b").isGitHub)
    }

    @Test func shareLinkURLUsesWebOrigin() {
        let link = WorkspaceShareLink(id: "s", code: "abc123", role: .member)
        #expect(link.url(webOrigin: URL(string: "https://multica.example/")!).absoluteString == "https://multica.example/join?code=abc123")
    }

    @Test func webAddressesFollowTheServer() {
        #expect(ServerConfiguration.cloud.webURL.absoluteString == "https://multica.ai")
        let selfHosted = ServerConfiguration(apiURL: URL(string: "http://192.168.1.5:8080/")!)
        #expect(selfHosted.webURL.absoluteString == "http://192.168.1.5:8080")
        #expect(
            ServerConfiguration.cloud.webSettingsURL(workspaceSlug: "acme", tab: "billing").absoluteString
                == "https://multica.ai/acme/settings?tab=billing")
    }

    @Test func tokenDecodesPlaintextOnlyOnCreate() throws {
        let json =
            #"{"id":"t","name":"CI","token_prefix":"mul_ab","expires_at":"2026-01-01T00:00:00Z","last_used_at":null,"created_at":"2025-12-01T00:00:00Z","token":"mul_secret"}"#
        let token = try JSONDecoder.multica.decode(PersonalAccessToken.self, from: Data(json.utf8))
        #expect(token.token == "mul_secret")
        #expect(token.isExpired(at: Date(timeIntervalSince1970: 1_800_000_000)))
    }

    @Test func notificationDefaultsAndPresets() {
        var prefs = NotificationPreferences()
        #expect(prefs.isOn(NotificationPreferences.comments))
        #expect(!prefs.isOn(NotificationPreferences.statusChanges))
        #expect(prefs.value(NotificationPreferences.othersIssues) == "key_updates")
        #expect(prefs.autoArchivePreset == .handled)

        prefs.preferences = NotificationPreferences.autoArchiveValues(for: .never)!
        #expect(prefs.autoArchivePreset == .never)
        #expect(prefs.preferences.count == 9)
        prefs.preferences["auto_archive_on_labels"] = "all"
        #expect(prefs.autoArchivePreset == .custom)
        #expect(prefs.patch(to: ["auto_archive_on_labels": "all", "mentions": "muted"]) == ["mentions": "muted"])
    }

    @Test func statusCategoriesNormaliseLegacyValues() {
        #expect(IssueStatusCategory(rawValue: "in_review").normalized == .started)
        #expect(IssueStatusCategory(rawValue: "canceled").normalized == .closed)
        #expect(IssueStatusCategory(rawValue: "custom").normalized.rawValue == "custom")

        let statuses = [
            IssueStatusDefinition(id: "a", key: "todo", name: "Todo", category: "todo", color: "#000", position: 2),
            IssueStatusDefinition(id: "b", key: "backlog", name: "Backlog", category: .unstarted, color: "#000", position: 1),
            IssueStatusDefinition(id: "c", key: "done", name: "Done", category: .done, color: "#000", position: 1),
            IssueStatusDefinition(id: "d", key: "old", name: "Old", category: .done, color: "#000", position: 0, archivedAt: .now),
        ]
        let grouped = IssueStatusDefinition.grouped(statuses)
        #expect(grouped.map(\.0) == [.unstarted, .done])
        #expect(grouped[0].1.map(\.id) == ["b", "a"])
        #expect(grouped[1].1.map(\.id) == ["c"])
    }

    @Test func reorderKeepsPositionsWithinTheCategory() {
        let statuses = [
            IssueStatusDefinition(id: "a", key: "a", name: "A", category: .started, color: "#000", position: 1),
            IssueStatusDefinition(id: "x", key: "x", name: "X", category: .done, color: "#000", position: 2),
            IssueStatusDefinition(id: "b", key: "b", name: "B", category: .started, color: "#000", position: 3),
        ]
        let reordered = StatusCatalogStore.applying(order: ["b", "a"], to: statuses)
        #expect(reordered.map(\.id) == ["b", "x", "a"])
        #expect(reordered.first { $0.id == "x" }?.position == 2)

        var ids = ["a", "b", "c", "d"]
        ids.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(ids == ["b", "c", "a", "d"])
    }

    @Test func paletteAndNames() {
        #expect(SettingsPalette.normalized("ABCDEF") == "#abcdef")
        #expect(SettingsPalette.normalized("#12345") == nil)
        #expect(SettingsName.validate("  bug  ", limit: 32) == "bug")
        #expect(SettingsName.validate(String(repeating: "x", count: 33), limit: 32) == nil)
        #expect(SettingsName.validate("a\u{0007}b", limit: 32) == nil)
        #expect(SettingsName.isTaken("Bug", among: ["bug "]))
    }

    @Test func propertyNamesAndOptions() {
        let others = [PropertyDefinition(id: "p", name: "Severity", type: .select)]
        #expect(PropertyDefinition.nameProblem("Due date", others: others) == .reserved)
        #expect(PropertyDefinition.nameProblem("severity", others: others) == .taken)
        #expect(PropertyDefinition.nameProblem("", others: others) == .invalid)
        #expect(PropertyDefinition.nameProblem("Effort", others: others) == nil)

        let options = [PropertyOption(name: " High ", color: "EF4444"), PropertyOption(name: "", color: "#000000")]
        let cleaned = PropertyDefinition.cleanedOptions(options)
        #expect(cleaned?.map(\.name) == ["High"])
        #expect(cleaned?.first?.color == "#ef4444")
        #expect(
            PropertyDefinition.cleanedOptions([PropertyOption(name: "A", color: "#000000"), PropertyOption(name: "a", color: "#000000")])
                == nil)
        #expect(PropertyDefinition.cleanedOptions([]) == nil)
    }

    @Test func quickActionRules() throws {
        #expect(QuickAction.hasTemplateToken("Summarise {{issue}}"))
        #expect(!QuickAction.hasTemplateToken("Summarise {issue}"))
        let mine = QuickAction(id: "q", name: "Mine", prompt: "p", visibility: .private, createdByID: "u1")
        #expect(mine.canManage(userID: "u1", role: .member))
        #expect(!mine.canManage(userID: "u2", role: .owner))
        let shared = QuickAction(id: "s", name: "Shared", prompt: "p", visibility: .public)
        #expect(!shared.canManage(userID: "u1", role: .member))
        #expect(shared.canManage(userID: "u1", role: .admin))

        let ordered = QuickAction.ordered([
            QuickAction(id: "1", name: "B", prompt: "", status: "archived", useCount: 9),
            QuickAction(id: "2", name: "Z", prompt: "", useCount: 1),
            QuickAction(id: "3", name: "A", prompt: "", useCount: 5),
        ])
        #expect(ordered.map(\.id) == ["3", "2", "1"])

        let body = try JSONEncoder.multica.encode(QuickActionWriteRequest(name: "N", target: .some(nil), prompt: "P"))
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: String])
        #expect(json["assignee_type"] == "")
        #expect(json["assignee_id"] == "")
    }

    @Test func workflowRules() throws {
        let json = #"""
            {"id":"w1","workspace_id":"ws","name":"Default","description":"","is_default":true,"owner_id":null,
             "steps":[{"status_key":"todo","handler":{"type":"agent","id":"ag1"},"instructions":"Go","next_status_key":"in_review"},
                      {"status_key":"done","handler":{"type":"none"},"instructions":""}],"project_ids":["p1"]}
            """#
        let workflow = try JSONDecoder.multica.decode(IssueWorkflow.self, from: Data(json.utf8))
        #expect(workflow.steps[0].handler == WorkflowHandler(type: .agent, id: "ag1"))
        #expect(workflow.steps[0].nextStatusKey == .inReview)
        #expect(!workflow.steps[1].acceptsHandoff)
        #expect(!workflow.canEdit(userID: "u1", role: .member))
        #expect(workflow.canEdit(userID: "u1", role: .admin))
        let mine = IssueWorkflow(id: "w2", name: "Mine", ownerID: "u1")
        #expect(mine.canEdit(userID: "u1", role: .member))
        #expect(IssueWorkflow.ordered([mine, workflow]).first?.isDefault == true)
        #expect(IssueWorkflow.validateName("default", others: []) == nil)
        #expect(IssueWorkflow.validateName("mine", others: [mine]) == nil)
        #expect(IssueWorkflow.validateName(" Review ", others: [mine]) == "Review")
    }

    @Test func mcpConfigAndNames() {
        #expect(WorkspaceMCPServer.isValidName("github-mcp_2", others: []))
        #expect(!WorkspaceMCPServer.isValidName("git hub", others: []))
        #expect(!WorkspaceMCPServer.isValidName("dup", others: [WorkspaceMCPServer(id: "1", name: "dup", transport: "stdio")]))
        #expect(MCPServerConfig.arguments(#"-y "@scope/server name" --flag"#) == ["-y", "@scope/server name", "--flag"])
        #expect(MCPServerConfig.pairs("A=1\nB = two\nbad", separator: "=") == ["A": "1", "B": "two"])
        let http = MCPServerConfig.http(url: "https://mcp.example/sse", headers: ["Authorization": "Bearer x"])
        #expect(http.isComplete)
        #expect(http.json["type"] == .string("http"))
        #expect(!MCPServerConfig.stdio(command: " ", args: [], env: [:]).isComplete)
    }

    @Test func channelLinksAndPermissions() {
        var install = ChannelInstallation(id: "i", agentID: "a", botUsername: "acme_bot")
        #expect(install.chatURL(on: .telegram)?.absoluteString == "https://t.me/acme_bot")
        install.appID = "cli_1"
        install.region = "lark"
        #expect(install.chatURL(on: .lark)?.host() == "applink.larksuite.com")
        #expect(ChannelsStore.canManage(.lark, agentOwnerID: "u1", userID: "u1", role: .member))
        #expect(!ChannelsStore.canManage(.slack, agentOwnerID: "u1", userID: "u1", role: .member))
        #expect(ChannelsStore.canManage(.slack, agentOwnerID: nil, userID: "u1", role: .admin))
    }
}

@Suite("Settings networking")
struct SettingsNetworkingTests {
    @Test func membersRequestAsksForGuests() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/workspaces/ws/members", json: "[]")
        _ = try await client(transport).membersIncludingGuests(workspaceID: "ws")
        #expect(transport.sentRequests.last?.value(forHTTPHeaderField: "X-Client-Capabilities") == "workspace-guests-v1")
    }

    @Test func tokenCreateSendsExpiry() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/api/tokens", json: #"{"id":"t","name":"CI","token_prefix":"mul_","token":"mul_x"}"#)
        let token = try await client(transport).createPersonalAccessToken(name: "CI", expiresInDays: 90)
        #expect(token.token == "mul_x")
        #expect(transport.sentRequests.last?.jsonBody == ["name": .string("CI"), "expires_in_days": .number(90)])
    }

    @Test func avatarUploadSavesAttachmentURL() async throws {
        let transport = MockTransport()
        transport.respond(
            "POST", "/api/upload-file", json: #"{"id":"a","filename":"a.jpg","url":"/uploads/a.jpg","content_type":"image/jpeg"}"#)
        transport.respond("PATCH", "/api/me", json: #"{"id":"u","name":"Dana","email":"d@x","avatar_url":"/uploads/a.jpg"}"#)
        let user = try await client(transport).uploadAvatar(Data([1, 2]), filename: "a.jpg", contentType: "image/jpeg")
        #expect(user.avatarURL == "/uploads/a.jpg")
        #expect(transport.sentRequests.last?.jsonBody == ["avatar_url": .string("/uploads/a.jpg")])
    }

    @Test func propertiesTreat404AsEmpty() async throws {
        let transport = MockTransport()
        #expect(try await client(transport).propertyCatalog().isEmpty)
        #expect(try await client(transport).quickActionCatalog().isEmpty)
    }

    @Test func statusReorderSendsCategoryAndSystemFlag() async throws {
        let transport = MockTransport()
        transport.respond("PATCH", "/api/issue-statuses/reorder", json: #"{"statuses":[]}"#)
        try await client(transport).reorderIssueStatuses(category: .started, ids: ["b", "a"])
        #expect(
            transport.sentRequests.last?.jsonBody
                == ["category": .string("started"), "ids": .array([.string("b"), .string("a")]), "include_system": .bool(true)])
    }

    @MainActor
    @Test func listStoreKeepsRowsWhenAWriteFails() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/labels", json: ##"{"labels":[{"id":"l1","name":"bug","color":"#ef4444"}]}"##)
        transport.respond("DELETE", "/api/labels/l1", status: 403, json: #"{"error":"nope"}"#)
        let api = client(transport)
        let store = SettingsListStore<IssueLabel> { try await api.labels(resourceType: "issue") }
        await store.refresh()
        #expect(store.items.count == 1)
        let removed = await store.remove("l1") { try await api.deleteLabel(id: "l1") }
        #expect(!removed)
        #expect(store.items.count == 1)
        #expect(store.mutationError == "nope")

        transport.respond("POST", "/api/labels", json: ##"{"id":"l2","name":"ios","color":"#3b82f6"}"##)
        await store.upsert { try await api.createLabel(LabelWriteRequest(resourceType: "issue", name: "ios", color: "#3b82f6")) }
        #expect(store.items.map(\.id) == ["l1", "l2"])
    }

    @MainActor
    @Test func notificationToggleRollsBackOnFailure() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/notification-preferences", json: #"{"workspace_id":"ws","preferences":{}}"#)
        transport.respond("PATCH", "/api/notification-preferences", status: 500, json: #"{"error":"down"}"#)
        let store = NotificationPreferencesStore(api: client(transport))
        await store.refresh()
        await store.setOn(NotificationPreferences.mentions, false)
        #expect(store.preferences.isOn(NotificationPreferences.mentions))
        #expect(store.mutationError == "down")

        transport.respond("PATCH", "/api/notification-preferences", json: #"{"workspace_id":"ws","preferences":{"mentions":"muted"}}"#)
        await store.setOn(NotificationPreferences.mentions, false)
        #expect(!store.preferences.isOn(NotificationPreferences.mentions))
        #expect(transport.sentRequests.last?.jsonBody == ["preferences": .object(["mentions": .string("muted")])])
    }

    @MainActor
    @Test func autoArchiveAnswersThePromptWhenAsked() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/notification-preferences", json: #"{"preferences":{},"auto_archive_prompt":true}"#)
        transport.respond("POST", "/api/notification-preferences/auto-archive-prompt", json: #"{"preferences":{}}"#)
        let store = NotificationPreferencesStore(api: client(transport))
        await store.refresh()
        await store.setAutoArchive(.never)
        #expect(transport.sentRequests.last?.url?.path == "/api/notification-preferences/auto-archive-prompt")
    }

    @MainActor
    @Test func codeStoreSendsWholeRepoListAndMergedSettings() async throws {
        let transport = MockTransport()
        let workspace =
            #"{"id":"ws","name":"A","slug":"a","issue_prefix":"A","settings":{"github_enabled":true},"repos":[{"url":"https://github.com/a/one"}]}"#
        transport.respond("GET", "/api/workspaces", json: "[\(workspace)]")
        transport.respond(
            "GET", "/api/workspaces/ws/github/installations", json: #"{"installations":[],"configured":true,"can_manage":true}"#)
        transport.respond("GET", "/api/config", json: #"{"vcs_integration_available":false}"#)
        transport.respond("PATCH", "/api/workspaces/ws", json: workspace)
        var saved: [WorkspaceSettings] = []
        let store = CodeSettingsStore(api: client(transport), workspaceID: "ws") { saved.append($0) }
        await store.refresh()
        #expect(store.gitHub.canManage)
        #expect(!store.canAdd(url: "git@github.com:a/one.git"))
        #expect(store.canAdd(url: "https://github.com/a/two"))

        await store.saveRepo(WorkspaceRepo(url: " https://github.com/a/two ", description: " "))
        #expect(
            transport.sentRequests.last?.jsonBody
                == [
                    "repos": .array([
                        .object(["url": .string("https://github.com/a/one")]), .object(["url": .string("https://github.com/a/two")]),
                    ])
                ])

        await store.set("co_authored_by_enabled", false)
        #expect(
            transport.sentRequests.last?.jsonBody
                == ["settings": .object(["github_enabled": .bool(true), "co_authored_by_enabled": .bool(false)])])
        #expect(saved.count == 2)
    }

    @MainActor
    @Test func membersStoreLoadsLinksOnlyForManagers() async throws {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/workspaces/ws/members",
            json: #"[{"id":"m1","workspace_id":"ws","user_id":"u1","role":"member","name":"Me","email":"me@x"}]"#)
        transport.respond("GET", "/api/workspaces/ws/invitations", json: "[]")
        let store = MembersAdminStore(api: client(transport), workspaceID: "ws", userID: "u1")
        await store.refresh()
        #expect(!store.permissions.canManageMembers)
        #expect(!transport.sentRequests.contains { $0.url?.path == "/api/workspaces/ws/share-links" })
    }
}
