#if DEBUG
    import Foundation

    /// Canned Team responses for `-ui-demo`: agents with their configuration,
    /// activity and runs, a squad and its roster, skills, runtimes with usage
    /// and local skills, and the usage dashboard. Writes answer with the
    /// unchanged record. Dates are relative to today so charts have data.
    enum DemoTeam {
        static func response(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 2, parts[0] == "api" else { return nil }
            switch parts[1] {
            case "agents": return agentsResponse(method: method, parts: parts)
            case "agent-activity-30d": return activity
            case "agent-run-counts": return #"[{"agent_id":"ag1","run_count":48},{"agent_id":"ag2","run_count":17}]"#
            case "agent-builder": return #"{"session_id":"builder-1","builder_agent_id":"ag-builder","runtime_id":"rt1"}"#
            case "squads": return squadsResponse(method: method, parts: parts)
            case "skills": return skillsResponse(method: method, parts: parts)
            case "runtimes": return runtimesResponse(method: method, parts: parts)
            case "dashboard": return dashboardResponse(parts: parts)
            default: return nil
            }
        }

        // MARK: Agents

        static func agent(
            _ id: String, _ name: String, _ description: String, owner: String, availability: String, instructions: String,
            skills: String = "", archived: Bool = false, status: String = "idle"
        ) -> String {
            #"""
            {"id":"\#(id)","workspace_id":"ws-1","name":"\#(name)","description":"\#(description)","instructions":"\#(instructions)","runtime_id":"rt1","runtime_availability":"\#(availability)","runtime_mode":"local","custom_args":["--max-turns","40"],"has_custom_env":true,"custom_env_key_count":2,"visibility":"workspace","permission_mode":"public_to","invocation_targets":[{"target_type":"workspace","target_id":null}],"status":"\#(status)","max_concurrent_tasks":3,"model":"claude-sonnet-5","thinking_level":"high","owner_id":"\#(owner)","skills":[\#(skills)],"created_at":"2026-10-01T09:00:00Z","updated_at":"2026-11-27T09:00:00Z","archived_at":\#(archived ? #""2026-11-20T09:00:00Z""# : "null")}
            """#
        }

        static let agentRecords: [String: String] = [
            "ag1": agent(
                "ag1", "Coding Agent", "Ships features and fixes bugs", owner: "u1", availability: "online",
                instructions: "Work in small, reviewed pull requests. Run the tests before asking for review.",
                skills:
                    #"{"id":"sk1","name":"Code review","description":"Reviews a diff for bugs"},{"id":"sk2","name":"Release notes","description":"Drafts notes from merged PRs","enabled":false}"#,
                status: "working"),
            "ag2": agent(
                "ag2", "Review Agent", "Reviews pull requests", owner: "u2", availability: "offline",
                instructions: "Review for correctness first, style second.",
                skills: #"{"id":"sk1","name":"Code review","description":"Reviews a diff for bugs"}"#),
            "ag3": agent(
                "ag3", "Legacy Triage", "Sorted the old support queue", owner: "u1", availability: "offline", instructions: "",
                archived: true),
        ]

        static func agentsResponse(method: String, parts: [String]) -> String? {
            if parts.count == 2 {
                return method == "GET"
                    ? "[\(["ag1", "ag2", "ag3"].compactMap { agentRecords[$0] }.joined(separator: ","))]" : agentRecords["ag1"]
            }
            guard let record = agentRecords[parts[2]] else { return nil }
            switch (method, parts.count > 3 ? parts[3] : nil) {
            case ("GET", nil), ("PUT", nil), ("POST", "archive"), ("POST", "restore"): return record
            case ("GET", "tasks"): return tasks(agentID: parts[2])
            case (_, "env"): return #"{"agent_id":"\#(parts[2])","custom_env":{"GITHUB_TOKEN":"****","LOG_LEVEL":"debug"}}"#
            case ("POST", "cancel-tasks"): return #"{"cancelled":1}"#
            case (_, "skills"): return "{}"
            default: return nil
            }
        }

        static func tasks(agentID: String) -> String {
            #"""
            [{"id":"at1","agent_id":"\#(agentID)","issue_id":"i2","status":"running","trigger_summary":"Inbox swipe actions feel sluggish","created_at":"\#(iso(daysAgo: 0, hour: 8))","started_at":"\#(iso(daysAgo: 0, hour: 8))"},
             {"id":"at2","agent_id":"\#(agentID)","issue_id":"i3","status":"completed","trigger_summary":"Design the issue detail screen","created_at":"\#(iso(daysAgo: 1, hour: 10))","completed_at":"\#(iso(daysAgo: 1, hour: 11))"},
             {"id":"at3","agent_id":"\#(agentID)","issue_id":"i7","status":"failed","failure_reason":"timeout","trigger_summary":"Stripe webhook retries","created_at":"\#(iso(daysAgo: 2, hour: 14))","completed_at":"\#(iso(daysAgo: 2, hour: 15))"}]
            """#
        }

        static var activity: String {
            let counts: [(Int, Int, Int)] = [
                (0, 5, 1), (1, 7, 0), (2, 3, 1), (3, 6, 0), (5, 4, 0), (6, 8, 2), (9, 5, 0), (12, 6, 1), (16, 3, 0), (20, 4, 0),
            ]
            let rows = counts.flatMap { days, total, failed in
                [
                    #"{"agent_id":"ag1","bucket_at":"\#(iso(daysAgo: days, hour: 0))","task_count":\#(total),"failed_count":\#(failed),"completed_count":\#(total - failed),"cancelled_count":0}"#,
                    #"{"agent_id":"ag2","bucket_at":"\#(iso(daysAgo: days, hour: 0))","task_count":\#(max(1, total / 3)),"failed_count":0,"completed_count":\#(max(1, total / 3)),"cancelled_count":0}"#,
                ]
            }
            return "[\(rows.joined(separator: ","))]"
        }

        // MARK: Squads

        static let squad = #"""
            {"id":"sq1","workspace_id":"ws-1","name":"Mobile squad","description":"Builds and reviews the iOS app","instructions":"The leader splits work into PR-sized issues.","leader_id":"ag1","creator_id":"u1","member_count":3,"handoff_mode":"leader","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z","archived_at":null}
            """#

        static func squadsResponse(method: String, parts: [String]) -> String? {
            if parts.count == 2 { return method == "GET" ? "[\(squad)]" : squad }
            guard parts[2] == "sq1" else { return nil }
            switch (parts.count > 3 ? parts[3] : nil, parts.count > 4 ? parts[4] : nil) {
            case (nil, _): return method == "DELETE" ? "{}" : squad
            case ("members", "status"):
                return #"""
                    {"members":[{"member_type":"agent","member_id":"ag1","status":"working","active_issues":[{"issue_id":"i2","identifier":"ACME-2","title":"Inbox swipe actions feel sluggish","issue_status":"in_progress"}],"last_active_at":null},
                     {"member_type":"agent","member_id":"ag2","status":"offline","active_issues":[],"last_active_at":null},
                     {"member_type":"member","member_id":"u2","status":null,"active_issues":[],"last_active_at":null}]}
                    """#
            case ("members", _):
                if method != "GET" {
                    return
                        #"{"id":"sm9","squad_id":"sq1","member_type":"member","member_id":"u1","role":"","created_at":"2026-11-28T00:00:00Z"}"#
                }
                return #"""
                    [{"id":"sm1","squad_id":"sq1","member_type":"agent","member_id":"ag1","role":"","created_at":"2026-11-01T00:00:00Z"},
                     {"id":"sm2","squad_id":"sq1","member_type":"agent","member_id":"ag2","role":"Reviewer","created_at":"2026-11-01T00:00:00Z"},
                     {"id":"sm3","squad_id":"sq1","member_type":"member","member_id":"u2","role":"QA","created_at":"2026-11-01T00:00:00Z"}]
                    """#
            default: return nil
            }
        }

        // MARK: Skills

        static let skills: [String: String] = [
            "sk1": #"""
            {"id":"sk1","workspace_id":"ws-1","name":"Code review","description":"Reviews a diff for bugs, missing tests and risky changes","created_by":"u1","created_at":"2026-10-01T00:00:00Z","updated_at":"2026-11-26T00:00:00Z","config":{},
             "content":"# Code review\n\nRead the whole diff before commenting.\n\n- Correctness first\n- Then tests\n- Style last","files":[{"id":"f1","skill_id":"sk1","path":"checklist.md","content":"1. Does it build?\n2. Are there tests?"}]}
            """#,
            "sk2": #"""
            {"id":"sk2","workspace_id":"ws-1","name":"Release notes","description":"Drafts release notes from merged pull requests","created_by":"u2","created_at":"2026-10-05T00:00:00Z","updated_at":"2026-11-20T00:00:00Z","config":{"origin":{"source_url":"https://github.com/acme/skills/tree/main/release-notes"}},
             "content":"# Release notes\n\nGroup changes by area and lead with user-visible ones.","files":[]}
            """#,
        ]

        static func skillsResponse(method: String, parts: [String]) -> String? {
            if parts.count == 2 {
                return method == "GET" ? "[\(["sk1", "sk2"].compactMap { skills[$0] }.joined(separator: ","))]" : skills["sk1"]
            }
            if parts[2] == "import" { return skills["sk2"] }
            if method == "DELETE" { return "{}" }
            return skills[parts[2]]
        }

        // MARK: Runtimes

        static let runtimes = #"""
            [{"id":"rt1","workspace_id":"ws-1","daemon_id":"d1","name":"Claude (studio.local)","runtime_mode":"local","provider":"claude","status":"online","device_info":"studio.local · macOS 26","owner_id":"u1","visibility":"public","metadata":{"cli_version":"0.9.4"},"max_concurrent_tasks":4,"last_seen_at":"2026-11-28T09:00:00Z"},
             {"id":"rt2","workspace_id":"ws-1","daemon_id":"d2","name":"Codex (build-box)","runtime_mode":"local","provider":"codex","status":"offline","device_info":"","owner_id":"u2","visibility":"private","metadata":{},"last_seen_at":"2026-11-26T18:00:00Z"}]
            """#

        static func runtimesResponse(method: String, parts: [String]) -> String? {
            if parts.count == 2 { return method == "GET" ? runtimes : nil }
            switch (parts.count > 3 ? parts[3] : nil, parts.count > 4 ? parts[4] : nil) {
            case ("usage", nil): return usageDaily(withDates: true)
            case ("usage", "by-agent"): return usageByAgent
            case ("usage", "by-hour"):
                let rows = [9, 10, 11, 14, 15, 16, 21].map {
                    #"{"hour":\#($0),"model":"claude-sonnet-5","input_tokens":\#(40_000 + $0 * 3_000),"output_tokens":9000,"cache_read_tokens":120000,"cache_write_tokens":0,"task_count":2}"#
                }
                return "[\(rows.joined(separator: ","))]"
            case ("local-skills", "import"):
                return #"{"id":"imp1","runtime_id":"rt1","skill_key":"pdf","status":"completed","skill":\#(skills["sk2"] ?? "null")}"#
            case ("local-skills", _):
                return #"""
                    {"id":"ls1","runtime_id":"rt1","status":"completed","supported":true,"skills":[
                     {"key":"pdf","name":"PDF tools","description":"Fill and split PDFs","source_path":"~/.claude/skills/pdf","provider":"claude","root":"provider","file_count":4},
                     {"key":"deploy","name":"Deploy","description":"Ships to staging","source_path":"~/.agents/skills/deploy","provider":"claude","root":"universal","file_count":2}]}
                    """#
            default: return nil
            }
        }

        // MARK: Dashboard

        static func dashboardResponse(parts: [String]) -> String? {
            switch parts.dropFirst(2).joined(separator: "/") {
            case "usage/daily": return usageDaily(withDates: true)
            case "usage/by-agent": return usageByAgent
            case "agent-runtime":
                return
                    #"[{"agent_id":"ag1","total_seconds":52200,"task_count":48,"failed_count":4,"cancelled_count":1},{"agent_id":"ag2","total_seconds":9100,"task_count":17,"failed_count":0,"cancelled_count":0}]"#
            case "runtime/daily":
                let rows = (0..<30).map { day in
                    #"{"date":"\#(dayKey(daysAgo: day))","total_seconds":\#(1500 + (day * 137) % 1900),"task_count":\#(1 + day % 4),"failed_count":\#(day % 7 == 0 ? 1 : 0),"cancelled_count":0}"#
                }
                return "[\(rows.joined(separator: ","))]"
            case "failures/by-agent":
                return
                    #"[{"agent_id":"ag1","failure_reason":"","task_count":43},{"agent_id":"ag1","failure_reason":"timeout","task_count":3},{"agent_id":"ag1","failure_reason":"runtime_offline","task_count":1},{"agent_id":"ag2","failure_reason":"","task_count":17}]"#
            default: return "[]"
            }
        }

        static func usageDaily(withDates: Bool) -> String {
            let rows = (0..<30).map { day in
                let input = 180_000 + (day * 7_919) % 220_000
                return
                    #"{"date":"\#(dayKey(daysAgo: day))","provider":"claude","model":"claude-sonnet-5","input_tokens":\#(input),"output_tokens":\#(input / 6),"cache_read_tokens":\#(input * 3),"cache_write_tokens":\#(input / 10),"task_count":\#(1 + day % 4)}"#
            }
            return "[\(rows.joined(separator: ","))]"
        }

        static let usageByAgent = #"""
            [{"agent_id":"ag1","provider":"claude","model":"claude-sonnet-5","input_tokens":5400000,"output_tokens":900000,"cache_read_tokens":16000000,"cache_write_tokens":500000,"task_count":48},
             {"agent_id":"ag2","provider":"claude","model":"claude-sonnet-5","input_tokens":1200000,"output_tokens":210000,"cache_read_tokens":3100000,"cache_write_tokens":90000,"task_count":17}]
            """#

        // MARK: Dates

        static func iso(daysAgo: Int, hour: Int) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date())) ?? Date()
            let date = calendar.date(byAdding: .hour, value: hour, to: day) ?? day
            return ISO8601DateFormatter().string(from: date)
        }

        static func dayKey(daysAgo: Int) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date())
        }
    }
#endif
