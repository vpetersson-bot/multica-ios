#if DEBUG
    import Foundation

    /// Canned autopilot detail for `-ui-demo`: triggers, run history, and
    /// answers for writes. The list itself stays in `DemoData.autopilots`.
    enum DemoAutopilots {
        static func response(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 3, parts[0] == "api", parts[1] == "autopilots" else { return nil }
            if parts[2] == "cron-preview" { return cronPreview }
            let id = parts[2]
            guard let autopilot = autopilots[id] else { return nil }
            switch (method, parts.count > 3 ? parts[3] : nil) {
            case ("GET", nil): return #"{"autopilot":\#(autopilot),"triggers":[\#(triggers[id] ?? "")],"collaborators":[]}"#
            case ("PATCH", nil): return autopilot
            case ("GET", "runs"): return id == "ap1" ? runs : #"{"runs":[],"total":0}"#
            case ("POST", "trigger"): return manualRun
            case ("POST", "triggers"), ("PATCH", "triggers"): return scheduleTrigger
            default: return nil
            }
        }

        static let autopilots: [String: String] = [
            "ap1": #"""
            {"id":"ap1","workspace_id":"ws-1","title":"Nightly triage","description":"Go through **new bug reports** from the last day.\n\n- Add labels and a priority\n- Close duplicates\n- Assign anything urgent","project_id":"p1","assignee_type":"agent","assignee_id":"ag1","status":"active","execution_mode":"create_issue","can_write":true,"last_run_at":"2026-11-28T02:00:00Z","next_run_at":"2026-11-29T02:00:00Z","trigger_kinds":["schedule","webhook"],"created_by_type":"member","created_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#,
            "ap2": #"""
            {"id":"ap2","workspace_id":"ws-1","title":"Weekly release notes","description":"Summarise merged pull requests.","assignee_type":"agent","assignee_id":"ag2","status":"paused","pause_reason":"agent_runtime_required","execution_mode":"run_only","can_write":true,"trigger_kinds":["schedule"],"created_by_type":"member","created_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#,
        ]

        static let scheduleTrigger = #"""
            {"id":"t1","autopilot_id":"ap1","kind":"schedule","enabled":true,"cron_expression":"TZ=UTC 0 2 * * 1-5","timezone":"UTC","next_run_at":"2026-11-29T02:00:00Z","label":null,"last_fired_at":"2026-11-28T02:00:00Z","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#

        static let triggers: [String: String] = [
            "ap1": scheduleTrigger + "," + #"""
                {"id":"t2","autopilot_id":"ap1","kind":"webhook","enabled":true,"webhook_token":"demo-token","webhook_path":"/api/webhooks/autopilots/demo-token","label":"Bug form","last_fired_at":"2026-11-27T15:30:00Z","created_at":"2026-11-02T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}
                """#,
            "ap2": #"""
            {"id":"t3","autopilot_id":"ap2","kind":"schedule","enabled":true,"cron_expression":"TZ=UTC 0 16 * * 5","timezone":"UTC","label":null,"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#,
        ]

        static let runs = #"""
            {"runs":[
             {"id":"run1","autopilot_id":"ap1","trigger_id":"t1","source":"schedule","status":"issue_created","issue_id":"i4","triggered_at":"2026-11-28T02:00:00Z","created_at":"2026-11-28T02:00:00Z"},
             {"id":"run2","autopilot_id":"ap1","trigger_id":"t2","source":"webhook","status":"completed","issue_id":"i7","triggered_at":"2026-11-27T15:30:00Z","completed_at":"2026-11-27T15:42:00Z","created_at":"2026-11-27T15:30:00Z"},
             {"id":"run3","autopilot_id":"ap1","trigger_id":null,"source":"manual","status":"skipped","failure_reason":"Coding Agent's runtime was offline.","reason_code":"runtime_offline","triggered_at":"2026-11-27T09:12:00Z","created_at":"2026-11-27T09:12:00Z"},
             {"id":"run4","autopilot_id":"ap1","trigger_id":"t1","source":"schedule","status":"failed","failure_reason":"The agent stopped with an error.","triggered_at":"2026-11-26T02:00:00Z","created_at":"2026-11-26T02:00:00Z"}],"total":4}
            """#

        static let manualRun = #"""
            {"id":"run5","autopilot_id":"ap1","trigger_id":null,"source":"manual","status":"issue_created","issue_id":"i5","triggered_at":"2026-11-28T09:30:00Z","created_at":"2026-11-28T09:30:00Z"}
            """#

        static let cronPreview = #"{"next_runs":["2026-11-30T02:00:00Z","2026-12-01T02:00:00Z","2026-12-02T02:00:00Z"]}"#
    }
#endif
