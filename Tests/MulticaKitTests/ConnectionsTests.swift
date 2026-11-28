import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Answers each route from a queue, repeating the last answer, so a test can
/// script a polled session: pending, pending, success.
private final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var scripts: [String: [(Int, String)]] = [:]
    private var sent: [URLRequest] = []

    func script(_ method: String, _ path: String, _ answers: [(Int, String)]) {
        lock.withLock { scripts["\(method) \(path)"] = answers }
    }

    func respond(_ method: String, _ path: String, status: Int = 200, json: String) { script(method, path, [(status, json)]) }

    var requests: [URLRequest] { lock.withLock { sent } }
    func count(_ method: String, _ path: String) -> Int {
        requests.filter { $0.httpMethod == method && $0.url?.path == path }.count
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        let answer = lock.withLock { () -> (Int, String) in
            sent.append(request)
            guard var queue = scripts[key], let first = queue.first else { return (404, #"{"error":"no route for \#(key)"}"#) }
            if queue.count > 1 {
                queue.removeFirst()
                scripts[key] = queue
            }
            return first
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.0, httpVersion: nil, headerFields: nil)!
        return (Data(answer.1.utf8), response)
    }
}

private func api(_ transport: ScriptedTransport) -> APIClient {
    APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.test")!), transport: transport)
}

private let noSleep: @Sendable (Duration) async throws -> Void = { _ in }

@MainActor
private func connectStore(_ transport: ScriptedTransport, _ channel: MessagingChannel, scan: Bool = true) -> ChannelConnectStore {
    ChannelConnectStore(
        api: api(transport), workspaceID: "ws", channel: channel, agentID: "ag1",
        method: channel.connectMethod(scanSupported: scan), sleep: noSleep)
}

@Suite("Connecting channels")
@MainActor
struct ChannelConnectTests {
    @Test func methodsFollowTheServer() {
        #expect(MessagingChannel.lark.connectMethod(scanSupported: false) == .larkScan)
        #expect(MessagingChannel.weixin.connectMethod(scanSupported: false) == .weixinScan)
        #expect(MessagingChannel.wecom.connectMethod(scanSupported: true) == .wecomScan)
        #expect(
            MessagingChannel.wecom.connectMethod(scanSupported: true, preferScan: false)
                == .credentials(MessagingChannel.wecom.credentialFields))
        #expect(MessagingChannel.wecom.connectMethod(scanSupported: false) == .credentials(MessagingChannel.wecom.credentialFields))
        #expect(MessagingChannel.slack.credentialFields.map(\.key) == ["bot_token", "app_token"])
        #expect(MessagingChannel.dingtalk.credentialFields.map(\.key) == ["client_id", "client_secret"])
    }

    @Test func credentialsAreTrimmedAndOptionalBlanksDropped() {
        let fields = MessagingChannel.wecom.credentialFields
        let body = ChannelCredentials(fields: fields, values: ["bot_id": " b1 ", "secret": "s\n", "bot_name": "  "])
        #expect(body.values == ["bot_id": "b1", "secret": "s"])
        #expect(!ChannelCredentials.isComplete(fields: fields, values: ["bot_id": "b1", "secret": " "]))
        #expect(ChannelCredentials.isComplete(fields: fields, values: ["bot_id": "b1", "secret": "x"]))
    }

    @Test func listDecodesInstallSupport() throws {
        let list = try JSONDecoder.multica.decode(
            ChannelInstallationList.self,
            from: Data(#"{"installations":[],"configured":true,"install_supported":true,"scan_install_supported":true}"#.utf8))
        #expect(list.isAvailable && list.scanInstallSupported)
        let old = try JSONDecoder.multica.decode(ChannelInstallationList.self, from: Data(#"{"installations":[],"configured":true}"#.utf8))
        #expect(!old.isAvailable)
    }

    @Test func telegramTokenConnects() async throws {
        let transport = ScriptedTransport()
        transport.respond(
            "POST", "/api/workspaces/ws/telegram/install",
            json: #"{"id":"tg1","agent_id":"ag1","status":"active","bot_username":"acme_bot"}"#)
        let store = connectStore(transport, .telegram)
        await store.submit(["bot_token": " 123:abc "])
        #expect(store.phase == .connected)
        #expect(store.installationID == "tg1")
        let request = try #require(transport.requests.last)
        #expect(request.url?.query == "agent_id=ag1")
        #expect(request.jsonBody == ["bot_token": .string("123:abc")])
    }

    @Test func refusedCredentialsKeepTheForm() async {
        let transport = ScriptedTransport()
        transport.respond(
            "POST", "/api/workspaces/ws/slack/install/byo", status: 400, json: #"{"error":"the app token belongs to another app"}"#)
        let store = connectStore(transport, .slack)
        await store.submit(["bot_token": "xoxb-1", "app_token": "xapp-1"])
        #expect(store.phase == .idle)
        #expect(store.formError == "the app token belongs to another app")
    }

    @Test func larkPollsUntilTheScanSucceeds() async {
        let transport = ScriptedTransport()
        transport.respond(
            "POST", "/api/workspaces/ws/lark/install/begin",
            json: #"{"session_id":"s1","qr_code_url":"https://open.feishu.cn/qr?x=1","expires_in_seconds":600,"poll_interval_seconds":1}"#)
        transport.script(
            "GET", "/api/workspaces/ws/lark/install/s1/status",
            [(200, #"{"status":"pending"}"#), (500, #"{"error":"blip"}"#), (200, #"{"status":"success","installation_id":"li1"}"#)])
        let store = connectStore(transport, .lark)
        await store.start()
        #expect(store.phase == .connected)
        #expect(store.installationID == "li1")
        #expect(store.qrPayload == "https://open.feishu.cn/qr?x=1")
        #expect(transport.count("GET", "/api/workspaces/ws/lark/install/s1/status") == 3)
        #expect(transport.requests.first?.url?.query?.contains("region=feishu") == true)
    }

    @Test func lostLarkSessionStopsPolling() async {
        let transport = ScriptedTransport()
        transport.respond("POST", "/api/workspaces/ws/lark/install/begin", json: #"{"session_id":"s1","qr_code_url":"q"}"#)
        transport.respond("GET", "/api/workspaces/ws/lark/install/s1/status", status: 404, json: #"{"error":"gone"}"#)
        let store = connectStore(transport, .lark)
        await store.start()
        #expect(store.phase == .failed(ChannelInstallSession.message(forErrorReason: "session_lost", channel: .lark)))
        #expect(transport.count("GET", "/api/workspaces/ws/lark/install/s1/status") == 1)
    }

    @Test func wecomQRArrivesOnALaterPoll() async throws {
        let transport = ScriptedTransport()
        transport.respond(
            "POST", "/api/workspaces/ws/wecom/install/begin", json: #"{"session_id":"w1","status":"creating","poll_interval_seconds":1}"#)
        transport.script(
            "GET", "/api/workspaces/ws/wecom/install/w1",
            [
                (200, #"{"status":"creating","poll_interval_seconds":1}"#),
                (
                    200,
                    #"{"status":"pending","qr_code_url":"https://work.weixin.qq.com/qr","expires_in_seconds":300,"poll_interval_seconds":1}"#
                ),
                (200, #"{"status":"error","error_reason":"expired","poll_interval_seconds":1}"#),
            ])
        let store = connectStore(transport, .wecom)
        await store.start()
        #expect(store.qrPayload == "https://work.weixin.qq.com/qr")
        #expect(store.phase == .failed(ChannelInstallSession.message(forErrorReason: "expired", channel: .wecom)))
        let begin = try #require(transport.requests.first)
        #expect(begin.value(forHTTPHeaderField: "Idempotency-Key")?.isEmpty == false)
    }

    @Test func weixinAsksForACodeThenConfirms() async throws {
        let transport = ScriptedTransport()
        transport.respond(
            "POST", "/api/workspaces/ws/weixin/logins",
            json: #"{"id":"l1","status":"wait","qr_code_url":"https://liteapp.weixin.qq.com/q/1","expires_at":"2026-11-28T10:00:00Z"}"#)
        transport.script(
            "POST", "/api/workspaces/ws/weixin/logins/l1/poll",
            [
                (200, #"{"id":"l1","status":"scaned","expires_at":""}"#),
                (200, #"{"id":"l1","status":"need_verifycode","expires_at":""}"#),
                (200, #"{"id":"l1","status":"confirmed","installation_id":"wx1","expires_at":""}"#),
            ])
        let store = connectStore(transport, .weixin)
        await store.start()
        #expect(store.phase == .needsCode)
        #expect(store.isScanned)
        await store.submitCode("abc")
        #expect(store.phase == .needsCode)
        await store.submitCode("123456")
        #expect(store.phase == .connected)
        #expect(store.installationID == "wx1")
        #expect(transport.requests.last?.jsonBody == ["verify_code": .string("123456")])
    }

    @Test func weixinNeverTakesAnUnprovenConfirmation() throws {
        let login = try JSONDecoder.multica.decode(WeixinLogin.self, from: Data(#"{"id":"l1","status":"confirmed"}"#.utf8))
        #expect(login.status == "error")
        let future = try JSONDecoder.multica.decode(WeixinLogin.self, from: Data(#"{"id":"l1","status":"something_new"}"#.utf8))
        #expect(future.status == "error")
        let verify = try JSONDecoder.multica.decode(WeixinLogin.self, from: Data(#"{"id":"l1","status":"scaned_need_verifycode"}"#.utf8))
        #expect(verify.needsVerificationCode && verify.isPending && !verify.pollsProvider)
    }

    @Test func closingCancelsAPendingWeixinLogin() async throws {
        let transport = ScriptedTransport()
        transport.respond("POST", "/api/workspaces/ws/weixin/logins", json: #"{"id":"l1","status":"wait","qr_code_url":"q"}"#)
        transport.respond("POST", "/api/workspaces/ws/weixin/logins/l1/poll", json: #"{"id":"l1","status":"need_verifycode"}"#)
        transport.respond("DELETE", "/api/workspaces/ws/weixin/logins/l1", json: "{}")
        let store = connectStore(transport, .weixin)
        await store.start()
        store.close()
        for _ in 0..<50 where transport.count("DELETE", "/api/workspaces/ws/weixin/logins/l1") == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(transport.count("DELETE", "/api/workspaces/ws/weixin/logins/l1") == 1)
    }

    @Test func availabilityAndConnectableAgents() async {
        let transport = ScriptedTransport()
        for channel in MessagingChannel.allCases {
            transport.respond(
                "GET", "/api/workspaces/ws/\(channel.rawValue)/installations", json: #"{"installations":[],"configured":false}"#)
        }
        transport.respond(
            "GET", "/api/workspaces/ws/lark/installations",
            json: #"{"installations":[{"id":"i1","agent_id":"mine","status":"active"}],"configured":true,"install_supported":true}"#)
        transport.respond(
            "GET", "/api/workspaces/ws/slack/installations", json: #"{"installations":[],"configured":true,"install_supported":true}"#)
        transport.respond(
            "GET", "/api/workspaces/ws/dingtalk/installations", json: #"{"installations":[],"configured":true,"install_supported":true}"#)
        let store = ChannelsStore(api: api(transport), workspaceID: "ws")
        await store.refresh()
        let mine = Agent(id: "mine", workspaceID: "ws", name: "Mine", ownerID: "u1")
        let theirs = Agent(id: "theirs", workspaceID: "ws", name: "Theirs", ownerID: "u2")
        let archived = Agent(id: "old", workspaceID: "ws", name: "Old", archivedAt: .distantPast, ownerID: "u1")

        #expect(store.connectableChannels(for: mine, isAdmin: false) == [.slack, .dingtalk])
        #expect(store.availability(.dingtalk, for: mine, userID: "u1", role: .member) == .available)
        #expect(store.availability(.slack, for: mine, userID: "u1", role: .member) == .askAdmin)
        #expect(store.availability(.slack, for: theirs, userID: "u1", role: .admin) == .available)
        #expect(store.availability(.telegram, for: theirs, userID: "u1", role: .admin) == .unavailable)
        #expect(ChannelsStore.connectableAgents([mine, theirs, archived], userID: "u1", role: .member).map(\.id) == ["mine"])
        #expect(ChannelsStore.connectableAgents([mine, theirs, archived], userID: "u1", role: .admin).map(\.id) == ["mine", "theirs"])
    }
}

private let pluginJSON = #"""
    {"id":"pl1","plugin_key":"acme.notes","name":"Notes","version":"1.0.0","package_version_id":"v1","enabled":true,
     "granted_scopes":["issues:read"],
     "config_schema":[{"key":"channel","type":"string","label":"Channel","required":true},
                      {"key":"limit","type":"number","label":"Limit","required":false},
                      {"key":"verbose","type":"bool","label":"Verbose","required":false},
                      {"key":"mode","type":"enum","label":"Mode","required":false,"options":["fast","safe"]},
                      {"key":"api_key","type":"secret","label":"API key","required":true}],
     "config":{"channel":"#general","limit":5},"configured_secrets":["api_key"],
     "surfaces":[{"key":"panel","type":"issue_panel","name":"Notes panel","entry":"index.html"}],
     "hooks":[{"key":"tools","name":"Tools","description":"","triggers":["agent"],"transport":"mcp"},
              {"key":"nightly","name":"Nightly","description":"","triggers":["schedule"],"transport":"http",
               "schedule":{"cron":"0 2 * * *","timezone":"UTC","next_run_at":"2026-11-29T02:00:00Z"}}],
     "resources":[],"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
    """#

@Suite("Plugins")
@MainActor
struct PluginsStoreTests {
    private func store(_ transport: ScriptedTransport, canManage: Bool = true) -> PluginsStore {
        PluginsStore(api: api(transport), workspaceID: "ws", canManage: canManage)
    }

    @Test func decodesSchemaHooksAndContributions() throws {
        let plugin = try JSONDecoder.multica.decode(PluginInstallation.self, from: Data(pluginJSON.utf8))
        #expect(plugin.configSchema.map(\.type) == [.string, .number, .bool, .enum, .secret])
        #expect(plugin.mcpHooks.map(\.key) == ["tools"])
        #expect(plugin.scheduledHooks.first?.schedule?.cron == "0 2 * * *")
        #expect(plugin.contributionSummaries.first == "Notes panel (issue_panel)")
    }

    @Test func configPayloadKeepsStoredSecretsUnlessTyped() throws {
        let plugin = try JSONDecoder.multica.decode(PluginInstallation.self, from: Data(pluginJSON.utf8))
        var draft = PluginConfigDraft(installation: plugin)
        #expect(draft.string("channel") == "#general")
        #expect(draft.numberText("limit") == "5")
        draft.setNumber("limit", text: "")
        draft.setBool("verbose", true)
        draft.setString("mode", "safe")
        #expect(draft.payload == ["channel": .string("#general"), "verbose": .bool(true), "mode": .string("safe")])
        draft.secrets["api_key"] = "sk-new"
        draft.values["unknown"] = .string("x")
        #expect(draft.payload["api_key"] == .string("sk-new"))
        #expect(draft.payload["unknown"] == nil)
    }

    @Test func membersDontLoadThePublishedPackages() async {
        let transport = ScriptedTransport()
        transport.respond("GET", "/api/workspaces/ws/plugins", json: #"{"plugins":[\#(pluginJSON)]}"#)
        let store = store(transport, canManage: false)
        await store.refresh()
        #expect(store.plugins.count == 1)
        #expect(transport.count("GET", "/api/workspaces/ws/plugins/packages") == 0)
    }

    @Test func reviewThenInstallGrantsTheShownScopes() async throws {
        let transport = ScriptedTransport()
        transport.respond("GET", "/api/workspaces/ws/plugins", json: #"{"plugins":[]}"#)
        transport.script(
            "GET", "/api/workspaces/ws/plugins/packages",
            [
                (
                    200,
                    #"{"packages":[{"id":"pk1","plugin_key":"acme.notes","name":"Notes","versions":[{"id":"v1","version":"1.0.0","digest":"abc","size_bytes":10,"published_at":"2026-11-01T00:00:00Z","installed":false}],"created_at":"2026-11-01T00:00:00Z"}]}"#
                ),
                (
                    200,
                    #"{"packages":[{"id":"pk1","plugin_key":"acme.notes","name":"Notes","versions":[{"id":"v1","version":"1.0.0","digest":"abc","size_bytes":10,"published_at":"2026-11-01T00:00:00Z","installed":true}],"created_at":"2026-11-01T00:00:00Z"}]}"#
                ),
            ])
        transport.respond(
            "POST", "/api/workspaces/ws/plugins/preview",
            json: #"""
                {"manifest":{"manifest_version":1,"key":"acme.notes","name":"Notes","version":"1.0.0","author":{"name":"Acme"},"scopes":["issues:read"],
                 "contributes":{"hooks":[{"key":"nightly","name":"Nightly","description":"","triggers":["schedule"],"schedule":{"cron":"0 2 * * *","timezone":"UTC"},"transport":{"type":"http","url":"https://x"}}]}},
                 "scopes":["issues:read"],"config_schema":[],"version_id":"v1","version":"1.0.0","digest":"abc","installed":false}
                """#)
        transport.respond("POST", "/api/workspaces/ws/plugins", status: 201, json: pluginJSON)
        let store = store(transport)
        await store.refresh()
        #expect(store.packages.first?.installedVersion == nil)

        await store.review(versionID: "v1")
        let preview = try #require(store.preview)
        #expect(preview.manifest.authorName == "Acme")
        #expect(preview.scheduledHooks.first?.transport == "http")

        let installed = await store.confirmInstall()
        #expect(installed?.id == "pl1")
        #expect(store.preview == nil)
        #expect(store.plugins.map(\.id) == ["pl1"])
        #expect(store.packages.first?.installedVersion?.id == "v1")
        let install = try #require(transport.requests.first { $0.httpMethod == "POST" && $0.url?.path == "/api/workspaces/ws/plugins" })
        #expect(install.jsonBody == ["version_id": .string("v1"), "granted_scopes": .array([.string("issues:read")])])
    }

    @Test func refusedToggleRollsBack() async {
        let transport = ScriptedTransport()
        transport.respond("GET", "/api/workspaces/ws/plugins", json: #"{"plugins":[\#(pluginJSON)]}"#)
        transport.respond("GET", "/api/workspaces/ws/plugins/packages", json: #"{"packages":[]}"#)
        transport.respond("POST", "/api/workspaces/ws/plugins/pl1/disable", status: 403, json: #"{"error":"admins only"}"#)
        let store = store(transport)
        await store.refresh()
        let plugin = store.plugins[0]
        await store.setEnabled(plugin, false)
        #expect(store.plugins[0].enabled)
        #expect(store.mutationError == "admins only")
    }

    @Test func configureSendsValuesAndPublishUploadsTheBundle() async throws {
        let transport = ScriptedTransport()
        transport.respond("GET", "/api/workspaces/ws/plugins", json: #"{"plugins":[\#(pluginJSON)]}"#)
        transport.respond("GET", "/api/workspaces/ws/plugins/packages", json: #"{"packages":[]}"#)
        transport.respond("PUT", "/api/workspaces/ws/plugins/pl1/config", json: pluginJSON)
        transport.respond(
            "POST", "/api/workspaces/ws/plugins/packages", status: 201,
            json:
                #"{"id":"pk2","plugin_key":"acme.new","name":"New","versions":[{"id":"v9","version":"0.1.0","digest":"d","size_bytes":3,"published_at":"2026-11-28T00:00:00Z","installed":false}],"created_at":"2026-11-28T00:00:00Z"}"#
        )
        let store = store(transport)
        await store.refresh()
        var draft = PluginConfigDraft(installation: store.plugins[0])
        draft.setString("channel", "#ops")
        #expect(await store.configure(store.plugins[0], draft: draft))
        let put = try #require(transport.requests.first { $0.httpMethod == "PUT" })
        #expect(put.jsonBody?["values"]?["channel"] == .string("#ops"))

        let published = await store.publish(Data("PK".utf8), filename: "new.zip")
        #expect(published?.versions.first?.version == "0.1.0")
        #expect(store.packages.map(\.id) == ["pk2"])
        let upload = try #require(transport.requests.last)
        #expect(upload.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data") == true)
        #expect(String(decoding: upload.httpBody ?? Data(), as: UTF8.self).contains(#"name="bundle"; filename="new.zip""#))
    }

    @Test func mcpSelectionSkipsDriftedTools() {
        let tools = [
            PluginMCPTool(name: "a", approved: true), PluginMCPTool(name: "b", approved: true, drifted: true), PluginMCPTool(name: "c"),
        ]
        #expect(PluginMCPTool.initialSelection(tools) == ["a"])
    }
}

@Suite("Plugin consent copy")
struct PluginConsentCopyTests {
    @Test func scopesAndSchedules() {
        #expect(PluginScope.description("net:api.example.com") == "Send data to api.example.com")
        #expect(PluginScope.description("issues:read") == "Read issues")
        #expect(!PluginScope.isKnown("admin:everything"))
        #expect(PluginHookSchedule(cron: "*/15 * * * *", timezone: "UTC").frequency == "Every 15 minutes")
        #expect(PluginHookSchedule(cron: "5 * * * *", timezone: "UTC").frequency == "Every hour at minute 5")
        #expect(PluginHookSchedule(cron: "0 2 * * *", timezone: "UTC").frequency == "Every day at 02:00")
        #expect(PluginHookSchedule(cron: "0 2 * * 1", timezone: "UTC").frequency == "Custom recurring schedule")
    }
}
