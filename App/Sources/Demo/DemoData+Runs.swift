#if DEBUG
    import Foundation

    /// Demo responses for agent runs, transcripts and chat turns. Running
    /// work is timestamped relative to now so elapsed timers read sensibly.
    extension DemoData {
        static func runsResponse(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            switch (method, parts.count) {
            case ("GET", 4) where parts[1] == "issues" && parts[3] == "task-runs":
                return issueRuns(issueID: parts[2])
            case ("POST", 6) where parts[1] == "issues" && parts[5] == "cancel":
                return task(id: parts[4], issueID: parts[2], status: "cancelled")
            case ("GET", 4) where parts[1] == "tasks" && parts[3] == "messages":
                return transcript(taskID: parts[2])
            case ("POST", 4) where parts[1] == "tasks" && parts[3] == "cancel":
                return task(id: parts[2], issueID: "", status: "cancelled")
            case ("POST", 3) where parts[1] == "chat" && parts[2] == "sessions":
                return newChatSession()
            case ("GET", 5) where parts[1] == "chat" && parts[4] == "pending-task":
                return pendingTask(sessionID: parts[3])
            case ("GET", 5) where parts[1] == "chat" && parts[3] == "s2" && parts[4] == "messages":
                return reviewMessages
            case ("POST", 5) where parts[1] == "chat" && parts[4] == "messages":
                return #"{"message_id":"cm-new","task_id":"t-chat-1","steered":true,"supports_queue":true,"created_at":"\#(iso(0))"}"#
            case ("PATCH", 4) where parts[1] == "chat", ("PATCH", 5) where parts[1] == "chat":
                return chatSession(id: parts[3], change: parts.count == 5 ? parts[4] : "rename")
            case ("POST", 2) where parts[1] == "upload-file":
                return uploadedFile
            default:
                return nil
            }
        }

        private static func newChatSession() -> String {
            #"{"id":"s-new","workspace_id":"ws-1","agent_id":"ag1","title":"","status":"active","created_at":"\#(iso(0))","updated_at":"\#(iso(0))"}"#
        }

        private static let uploadedFile = #"""
            {"id":"att-1","filename":"Photo.jpg","url":"https://demo.invalid/att-1.jpg","download_url":"https://demo.invalid/att-1.jpg","content_type":"image/jpeg","size_bytes":1024}
            """#

        private static func iso(_ offset: TimeInterval) -> String {
            Date.now.addingTimeInterval(offset).formatted(.iso8601)
        }

        private static func task(id: String, issueID: String, status: String) -> String {
            #"{"id":"\#(id)","agent_id":"ag1","issue_id":"\#(issueID)","status":"\#(status)","created_at":"\#(iso(-300))","completed_at":"\#(iso(0))"}"#
        }

        static func issueRuns(issueID: String) -> String {
            #"""
            [{"id":"t-run-1","agent_id":"ag1","issue_id":"\#(issueID)","status":"running","trigger_comment_id":"c2","trigger_summary":"Tighten the property chip spacing","created_at":"\#(iso(-260))","dispatched_at":"\#(iso(-250))","started_at":"\#(iso(-247))"},
             {"id":"t-run-2","agent_id":"ag1","issue_id":"\#(issueID)","status":"failed","trigger_comment_id":"c1","trigger_summary":"Add dark mode screenshots","error":"Simulator failed to boot","created_at":"\#(iso(-9000))","started_at":"\#(iso(-8990))","completed_at":"\#(iso(-8400))"},
             {"id":"t-run-3","agent_id":"ag2","issue_id":"\#(issueID)","status":"completed","created_at":"\#(iso(-90000))","started_at":"\#(iso(-89990))","completed_at":"\#(iso(-88000))"}]
            """#
        }

        /// A run reading code, running tests and reporting back. The running
        /// run's last tool call has no result yet.
        static func transcript(taskID: String) -> String {
            let finished = taskID != "t-run-1" && taskID != "t-chat-1"
            let tail =
                finished
                ? #",{"task_id":"\#(taskID)","seq":8,"type":"tool_result","tool":"Bash","call_id":"c3","output":"Build succeeded"},{"task_id":"\#(taskID)","seq":9,"type":"text","content":"Done. The chips now use 8 pt spacing and wrap on compact widths."}"#
                : ""
            return #"""
                [{"task_id":"\#(taskID)","seq":1,"type":"thinking","content":"The chips sit in a horizontal scroll view; spacing comes from PropertyChip padding."},
                 {"task_id":"\#(taskID)","seq":2,"type":"text","content":"I'll start by reading the issue detail view, then run the tests."},
                 {"task_id":"\#(taskID)","seq":3,"type":"tool_use","tool":"Read","call_id":"c1","input":{"file_path":"App/Sources/Issues/IssueDetailView.swift"}},
                 {"task_id":"\#(taskID)","seq":4,"type":"tool_result","tool":"Read","call_id":"c1","output":"struct PropertyChip<Icon: View, Content: View>: View {\n    @ViewBuilder var icon: Icon\n    …\n}"},
                 {"task_id":"\#(taskID)","seq":5,"type":"tool_use","tool":"Bash","call_id":"c2","input":{"command":"swift test --parallel","description":"Run the package tests"}},
                 {"task_id":"\#(taskID)","seq":6,"type":"tool_result","tool":"Bash","call_id":"c2","output":"✔ Test run with 61 tests in 13 suites passed after 0.09 seconds."},
                 {"task_id":"\#(taskID)","seq":7,"type":"tool_use","tool":"Bash","call_id":"c3","input":{"command":"xcodebuild build -scheme Multica"}}\#(tail)]
                """#
        }

        static func pendingTask(sessionID: String) -> String {
            guard sessionID == "s1" else { return "{}" }
            return #"""
                {"task_id":"t-chat-1","status":"running","created_at":"\#(iso(-40))","supports_queue":true,"can_supplement":true,
                 "queued_tasks":[{"task_id":"t-chat-2","status":"queued","created_at":"\#(iso(-10))","content":"Then sketch the inspector panel"}]}
                """#
        }

        static let reviewMessages = #"""
            [{"id":"rm1","chat_session_id":"s2","role":"user","content":"Can you review the naming in the chat stores?","created_at":"2026-11-27T14:50:00Z"},
             {"id":"rm2","chat_session_id":"s2","role":"assistant","task_id":"t-chat-9","content":"Done. Four notes on naming:\n\n- `isAgentWorking` reads well\n- Rename `deliver` to `post`\n- Prefer `quickActions` over `suggestions`\n- Keep `PendingMessage`","created_at":"2026-11-27T15:00:00Z",
              "quick_actions":[{"label":"Apply the naming fixes","prompt":"Apply the naming fixes you suggested.","primary":true},{"label":"Explain the second note","prompt":"Explain the second note."}]}]
            """#

        /// `PATCH /api/chat/sessions/{id}[/pin|/archive]` answers with the session as changed.
        /// The demo can't see the request body, so pin and archive toggle.
        static func chatSession(id: String, change: String) -> String? {
            guard var sessions = try? JSONSerialization.jsonObject(with: Data(chatSessions.utf8)) as? [[String: Any]],
                let index = sessions.firstIndex(where: { $0["id"] as? String == id })
            else { return nil }
            switch change {
            case "pin": sessions[index]["pinned"] = !(sessions[index]["pinned"] as? Bool ?? false)
            case "archive": sessions[index]["status"] = sessions[index]["status"] as? String == "archived" ? "active" : "archived"
            default: break
            }
            let data = try? JSONSerialization.data(withJSONObject: sessions[index])
            return data.map { String(decoding: $0, as: UTF8.self) }
        }
    }
#endif
