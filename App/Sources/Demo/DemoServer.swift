#if DEBUG
    import Foundation
    import MulticaKit

    #if canImport(FoundationNetworking)
        import FoundationNetworking
    #endif

    /// Canned API responses for UI tests and screenshots (`-ui-demo` launch argument).
    /// Lets the signed-in app run without a server; only compiled into debug builds.
    struct DemoTransport: HTTPTransport {
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let method = request.httpMethod ?? "GET"
            let path = request.url?.path ?? ""
            if let media = DemoMedia.data(method: method, path: path) {
                return (media, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let body =
                DemoProjectAccess.response(method: method, path: path, body: request.httpBody)
                ?? DemoInbox.response(method: method, path: path, body: request.httpBody)
                ?? DemoWork.response(method: method, path: path, body: request.httpBody)
                ?? DemoRuntimes.response(method: method, path: path, body: request.httpBody)
                ?? DemoChat.response(method: method, path: path, body: request.httpBody)
                ?? DemoData.response(method: method, path: path) ?? "{}"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    /// Starting a chat from the agent picker: a new, empty conversation.
    enum DemoChat {
        static func response(method: String, path: String, body: Data?) -> String? {
            if method == "POST", path == "/api/chat/sessions" {
                let fields = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let agent = fields?["agent_id"] as? String ?? "ag1"
                return
                    #"{"id":"s-new-\#(agent)","workspace_id":"ws-1","agent_id":"\#(agent)","title":"","status":"active","has_unread":false,"created_at":"2026-11-28T09:00:00Z","updated_at":"2026-11-28T09:00:00Z"}"#
            }
            if method == "GET", path.hasPrefix("/api/chat/sessions/s-new-"), path.hasSuffix("/messages") { return "[]" }
            return nil
        }
    }

    /// A socket that stays silent until closed.
    struct DemoWebSocketConnector: WebSocketConnector {
        func connect(to url: URL) -> any WebSocketConnection { SilentSocket() }
    }

    private final class SilentSocket: WebSocketConnection, @unchecked Sendable {
        func send(_ text: String) async throws {}
        func receive() async throws -> String {
            try await Task.sleep(for: .seconds(3600))
            throw CancellationError()
        }
        func close() {}
    }

    enum DemoData {
        static let server = ServerConfiguration(apiURL: URL(string: "https://demo.invalid")!)
        static let session = StoredSession(server: server, token: "demo", workspaceSlug: "acme")

        static func response(method: String, path: String) -> String? {
            if let team = DemoTeam.response(method: method, path: path) { return team }
            if let response = runsResponse(method: method, path: path) { return response }
            if let project = DemoProjects.response(method: method, path: path) { return project }
            if let settings = DemoSettings.response(method: method, path: path) { return settings }
            if let response = DemoAutopilots.response(method: method, path: path) ?? DemoDocs.response(method: method, path: path) {
                return response
            }
            switch (method, path) {
            case ("GET", "/api/me"): return me
            case ("POST", "/api/auth/refresh"): return #"{"renewed":false}"#
            case ("GET", "/api/workspaces"): return workspaces
            case ("GET", "/api/workspaces/ws-1/members"): return members
            case ("GET", "/api/agents"): return agents
            case ("GET", "/api/squads"): return squads
            case ("GET", "/api/issue-statuses"): return #"{"statuses":[]}"#
            case ("GET", "/api/labels"): return #"{"labels":[\#(labelIOS),\#(labelBug)]}"#
            case ("GET", "/api/projects"): return projects
            case ("GET", "/api/issues"): return #"{"issues":[\#(issues.joined(separator: ","))],"total":\#(issues.count)}"#
            case ("GET", "/api/issues/subscribed"): return #"{"issue_ids":["i3","i4"]}"#
            case ("GET", "/api/working-agents"):
                return #"[{"id":"ag1","name":"Coding Agent","avatar_url":null,"running_task_count":1,"issue_ids":["i2"]}]"#
            case ("GET", "/api/chat/sessions"): return chatSessions
            case ("GET", "/api/autopilots"): return autopilots
            default: break
            }
            if let response = DemoIssueEditing.response(method: method, path: path) { return response }
            if method == "GET", path.hasPrefix("/api/issues/"), path.hasSuffix("/timeline") { return timeline }
            if method == "GET", path.hasPrefix("/api/issues/") { return issue(atPath: path) }
            if method == "GET", path.hasPrefix("/api/chat/sessions/"), path.hasSuffix("/messages") { return chatMessages }
            return nil
        }

        /// `GET /api/issues/{id-or-identifier}` answers with that issue, so opening
        /// ACME-2 shows ACME-2. Unknown ids and other issue sub-resources keep
        /// the previous fallback (ACME-3).
        static func issue(atPath path: String) -> String {
            let parts = path.split(separator: "/")
            guard parts.count == 3 else { return issues[2] }
            let key = String(parts[2])
            return issues.first { $0.contains(#""id":"\#(key)","#) || $0.contains(#""identifier":"\#(key)","#) }
                ?? issues[2]
        }

        static let me = #"{"id":"u1","name":"Dana Designer","email":"dana@example.com"}"#
        static let workspaces = #"[{"id":"ws-1","name":"Acme Robotics","slug":"acme","issue_prefix":"ACME"}]"#
        static let members = #"""
            [{"id":"m1","workspace_id":"ws-1","user_id":"u1","role":"owner","name":"Dana Designer","email":"dana@example.com"},
             {"id":"m2","workspace_id":"ws-1","user_id":"u2","role":"member","name":"Sam Engineer","email":"sam@example.com"}]
            """#
        static let agents = #"""
            [{"id":"ag1","workspace_id":"ws-1","name":"Coding Agent","description":"Ships features and fixes bugs","runtime_id":"r1","runtime_availability":"online"},
             {"id":"ag2","workspace_id":"ws-1","name":"Review Agent","description":"Reviews pull requests","runtime_id":"r1","runtime_availability":"offline"}]
            """#
        static let squads = #"[{"id":"sq1","name":"Mobile squad"}]"#
        static let labelIOS = ##"{"id":"l1","name":"ios","color":"#3b82f6"}"##
        static let labelBug = ##"{"id":"l2","name":"bug","color":"#ef4444"}"##
        static let projects = #"""
            {"projects":[
             {"id":"p1","workspace_id":"ws-1","title":"Mobile launch","icon":"📱","status":"in_progress","priority":"high","lead_type":"member","lead_id":"u1","issue_count":12,"done_count":5,"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-28T08:00:00Z"},
             {"id":"p2","workspace_id":"ws-1","title":"Onboarding revamp","icon":"🚀","status":"planned","priority":"medium","issue_count":4,"done_count":0,"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-27T08:00:00Z"}],"total":2}
            """#

        static func issue(_ n: Int, _ title: String, _ status: String, _ priority: String, assignee: String, labels: String = "") -> String
        {
            let assigneeType = assignee.hasPrefix("ag") ? "agent" : "member"
            return #"""
                {"id":"i\#(n)","workspace_id":"ws-1","number":\#(n),"identifier":"ACME-\#(n)","title":"\#(title)","description":"## Context\n\nMake the **issue detail** screen feel native. See `docs/SCREENS.md`.\n\n- Property chips\n- Threaded comments","status":"\#(status)","priority":"\#(priority)","assignee_type":"\#(assigneeType)","assignee_id":"\#(assignee)","creator_type":"member","creator_id":"u1","project_id":"p1","position":\#(n),"due_date":"2026-12-05","labels":[\#(labels)],"created_at":"2026-11-20T09:00:00Z","updated_at":"2026-11-28T0\#(n % 9):00:00Z"}
                """#
        }

        static let issues = [
            issue(1, "Ship sign-in with one-time codes", "done", "high", assignee: "u1", labels: labelIOS),
            issue(2, "Inbox swipe actions feel sluggish", "in_progress", "urgent", assignee: "ag1", labels: "\(labelIOS),\(labelBug)"),
            issue(3, "Design the issue detail screen", "in_review", "medium", assignee: "u1", labels: labelIOS),
            issue(4, "Realtime reconnect drops events", "todo", "high", assignee: "ag1", labels: labelBug),
            issue(5, "Workspace switcher on iPad", "todo", "medium", assignee: "u1"),
            issue(6, "Write onboarding copy", "backlog", "low", assignee: "u2"),
            issue(7, "Stripe webhook retries", "blocked", "high", assignee: "ag2"),
        ]

        static let timeline = #"""
            [{"type":"activity","id":"a1","actor_type":"member","actor_id":"u1","created_at":"2026-11-20T09:00:00Z","action":"created","details":{}},
             {"type":"comment","id":"c1","actor_type":"agent","actor_id":"ag1","created_at":"2026-11-27T10:00:00Z","content":"I drafted the layout with **property chips** and a pinned composer. Screenshots attached in the PR.","parent_id":null,"comment_type":"comment","reactions":[{"id":"r1","actor_type":"member","actor_id":"u1","emoji":"🎉"}],"attachments":[{"id":"at1","filename":"detail-layout.png","url":"/api/attachments/at1/download","content_type":"image/png","size_bytes":48213}]},
             {"type":"comment","id":"c2","actor_type":"member","actor_id":"u1","created_at":"2026-11-27T10:20:00Z","content":"Looks great. Can we also cover dark mode?\n\n![Dark mode sketch](/mockups/dark-mode.png)","parent_id":"c1","comment_type":"comment","reactions":[],"attachments":[]},
             {"type":"activity","id":"a2","actor_type":"agent","actor_id":"ag1","created_at":"2026-11-27T11:00:00Z","action":"status_changed","details":{"from":"in_progress","to":"in_review"}}]
            """#

        static let chatSessions = #"""
            [{"id":"s1","workspace_id":"ws-1","agent_id":"ag1","title":"Plan the iPad layout","status":"active","has_unread":true,"pinned":true,"last_message":{"content":"Here's a split-view plan with a sidebar for views and projects.","role":"assistant","created_at":"2026-11-28T08:40:00Z"},"created_at":"2026-11-28T08:00:00Z","updated_at":"2026-11-28T08:40:00Z"},
             {"id":"s2","workspace_id":"ws-1","agent_id":"ag2","title":"Review checklist","status":"active","has_unread":false,"last_message":{"content":"Done. Four notes on naming.","role":"assistant","created_at":"2026-11-27T15:00:00Z"},"created_at":"2026-11-27T14:00:00Z","updated_at":"2026-11-27T15:00:00Z"},
             {"id":"s3","workspace_id":"ws-1","agent_id":"ag1","title":"Old release plan","status":"archived","has_unread":false,"created_at":"2026-11-01T09:00:00Z","updated_at":"2026-11-02T09:00:00Z"}]
            """#

        static let chatMessages = #"""
            [{"id":"cm1","chat_session_id":"s1","role":"user","content":"How should the iPad layout work?","created_at":"2026-11-28T08:38:00Z"},
             {"id":"cm2","chat_session_id":"s1","role":"assistant","content":"Use a **split view**: views and projects in the sidebar, the issue list in the middle, and the detail on the right.","created_at":"2026-11-28T08:40:00Z"}]
            """#

        static let autopilots = #"""
            {"autopilots":[
             {"id":"ap1","title":"Nightly triage","assignee_type":"agent","assignee_id":"ag1","status":"active","execution_mode":"create_issue","trigger_kinds":["schedule"],"next_run_at":"2026-11-29T02:00:00Z","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"},
             {"id":"ap2","title":"Weekly release notes","assignee_type":"agent","assignee_id":"ag2","status":"paused","execution_mode":"run_only","trigger_kinds":["schedule"],"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}],"total":2}
            """#
    }
#endif
