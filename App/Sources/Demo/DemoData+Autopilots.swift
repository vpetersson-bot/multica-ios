#if DEBUG
    import Foundation

    /// Canned autopilot detail for `-ui-demo`: triggers with event filters,
    /// run history, webhook deliveries, subscribers and access, and answers
    /// for writes. The list itself stays in `DemoData.autopilots`.
    enum DemoAutopilots {
        static func response(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 3, parts[0] == "api", parts[1] == "autopilots" else { return nil }
            if parts[2] == "cron-preview" { return cronPreview }
            let id = parts[2]
            guard let autopilot = autopilots[id] else { return nil }
            let child = parts.count > 4 ? parts[4] : nil
            switch (method, parts.count > 3 ? parts[3] : nil) {
            case ("GET", nil):
                return #"{"autopilot":\#(autopilot),"triggers":[\#(triggers[id] ?? "")],"collaborators":[\#(collaborators[id] ?? "")]}"#
            // Without `subscribers`, so the app keeps the list it just sent.
            case ("PATCH", nil):
                return autopilot.replacingOccurrences(of: #","subscribers":[{"user_type":"member","user_id":"u1"}]"#, with: "")
            case ("GET", "runs"): return id == "ap1" ? runs : #"{"runs":[],"total":0}"#
            case ("POST", "trigger"): return manualRun
            case ("PATCH", "triggers") where child == "t2": return webhookTrigger
            case ("POST", "triggers"), ("PATCH", "triggers"): return scheduleTrigger
            case ("POST", "collaborators"), ("DELETE", "collaborators"): return #"{"collaborators":[\#(collaborators[id] ?? "")]}"#
            case ("GET", "deliveries") where id == "ap1":
                guard let child else { return deliveryList }
                return deliveryDetails[child]
            case ("POST", "deliveries"): return replayedDelivery
            case ("GET", "deliveries"): return #"{"deliveries":[],"total":0}"#
            default: return nil
            }
        }

        static let autopilots: [String: String] = [
            "ap1": #"""
            {"id":"ap1","workspace_id":"ws-1","title":"Nightly triage","description":"Go through **new bug reports** from the last day.\n\n- Add labels and a priority\n- Close duplicates\n- Assign anything urgent","project_id":"p1","assignee_type":"agent","assignee_id":"ag1","status":"active","execution_mode":"create_issue","can_write":true,"can_manage_access":true,"subscribers":[{"user_type":"member","user_id":"u1"}],"last_run_at":"2026-11-28T02:00:00Z","next_run_at":"2026-11-29T02:00:00Z","trigger_kinds":["schedule","webhook"],"created_by_type":"member","created_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#,
            "ap2": #"""
            {"id":"ap2","workspace_id":"ws-1","title":"Weekly release notes","description":"Summarise merged pull requests.","assignee_type":"agent","assignee_id":"ag2","status":"paused","pause_reason":"agent_runtime_required","execution_mode":"run_only","can_write":true,"trigger_kinds":["schedule"],"created_by_type":"member","created_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#,
        ]

        static let scheduleTrigger = #"""
            {"id":"t1","autopilot_id":"ap1","kind":"schedule","enabled":true,"cron_expression":"TZ=UTC 0 2 * * 1-5","timezone":"UTC","next_run_at":"2026-11-29T02:00:00Z","label":null,"last_fired_at":"2026-11-28T02:00:00Z","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
            """#

        static let webhookTrigger = #"""
            {"id":"t2","autopilot_id":"ap1","kind":"webhook","enabled":true,"webhook_token":"demo-token","webhook_path":"/api/webhooks/autopilots/demo-token","provider":"github","label":"Bug form","event_filters":[{"event":"issues","actions":["opened","reopened"],"conditions":[{"path":"issue.labels.*.name","op":"in","values":["bug","crash"],"ignore_case":true}]},{"event":"workflow_run","actions":["completed"]}],"last_fired_at":"2026-11-27T15:30:00Z","created_at":"2026-11-02T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}
            """#

        static let collaborators: [String: String] = [
            "ap1": #"{"user_type":"member","user_id":"u2","granted_by":"u1","created_at":"2026-11-03T00:00:00Z"}"#
        ]

        static let triggers: [String: String] = [
            "ap1": scheduleTrigger + "," + webhookTrigger,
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

        static let deliveryList = #"""
            {"deliveries":[
             {"id":"d1","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","dedupe_key":"5f1c9a40-ae1b-11ef-8e2b-3a5c0f0e6b1d","dedupe_source":"x-github-delivery","signature_status":"valid","status":"dispatched","attempt_count":1,"dispatch_attempts":1,"available_at":"2026-11-27T15:30:00Z","content_type":"application/json","response_status":202,"autopilot_run_id":"run2","replayed_from_delivery_id":null,"error":null,"reason_code":null,"received_at":"2026-11-27T15:30:00Z","last_attempt_at":"2026-11-27T15:30:01Z","created_at":"2026-11-27T15:30:00Z"},
             {"id":"d2","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","dedupe_key":"7a2d1b10-ae1b-11ef-9c1a-3a5c0f0e6b1d","dedupe_source":"x-github-delivery","signature_status":"valid","status":"ignored","attempt_count":1,"dispatch_attempts":0,"available_at":"2026-11-27T12:05:00Z","content_type":"application/json","response_status":202,"error":null,"reason_code":"payload_filtered","payload_condition_failure":{"filter_index":0,"condition_index":0,"condition":{"path":"issue.labels.*.name","op":"in","values":["bug","crash"],"ignore_case":true},"actual_values":["enhancement"],"missing":false,"truncated":false},"received_at":"2026-11-27T12:05:00Z","last_attempt_at":"2026-11-27T12:05:00Z","created_at":"2026-11-27T12:05:00Z"},
             {"id":"d3","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","signature_status":"invalid","status":"rejected","attempt_count":1,"dispatch_attempts":0,"available_at":"2026-11-26T08:44:00Z","content_type":"application/json","response_status":401,"error":"signature verification failed","received_at":"2026-11-26T08:44:00Z","last_attempt_at":"2026-11-26T08:44:00Z","created_at":"2026-11-26T08:44:00Z"}],"total":3}
            """#

        static let rawBody =
            #"{\n  \"action\": \"opened\",\n  \"issue\": {\n    \"number\": 482,\n    \"title\": \"App crashes when opening a shared link\",\n    \"labels\": [{ \"name\": \"bug\" }]\n  },\n  \"repository\": { \"full_name\": \"acme/robot-app\" }\n}"#

        static let deliveryDetails: [String: String] = [
            "d1": #"""
            {"id":"d1","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","dedupe_key":"5f1c9a40-ae1b-11ef-8e2b-3a5c0f0e6b1d","dedupe_source":"x-github-delivery","signature_status":"valid","status":"dispatched","attempt_count":1,"dispatch_attempts":1,"available_at":"2026-11-27T15:30:00Z","content_type":"application/json","response_status":202,"autopilot_run_id":"run2","received_at":"2026-11-27T15:30:00Z","last_attempt_at":"2026-11-27T15:30:01Z","created_at":"2026-11-27T15:30:00Z","selected_headers":{"Content-Type":"application/json","User-Agent":"GitHub-Hookshot/4c1e2b7","X-GitHub-Delivery":"5f1c9a40-ae1b-11ef-8e2b-3a5c0f0e6b1d","X-GitHub-Event":"issues"},"raw_body":"\#(rawBody)","response_body":"{\"status\":\"accepted\",\"run_id\":\"run2\"}"}
            """#,
            "d2": #"""
            {"id":"d2","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","signature_status":"valid","status":"ignored","attempt_count":1,"dispatch_attempts":0,"response_status":202,"reason_code":"payload_filtered","payload_condition_failure":{"filter_index":0,"condition_index":0,"condition":{"path":"issue.labels.*.name","op":"in","values":["bug","crash"],"ignore_case":true},"actual_values":["enhancement"],"missing":false,"truncated":false},"received_at":"2026-11-27T12:05:00Z","last_attempt_at":"2026-11-27T12:05:00Z","created_at":"2026-11-27T12:05:00Z","selected_headers":{"X-GitHub-Event":"issues"},"raw_body":"{\"action\":\"opened\",\"issue\":{\"number\":481,\"labels\":[{\"name\":\"enhancement\"}]}}"}
            """#,
            "d3": #"""
            {"id":"d3","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","signature_status":"invalid","status":"rejected","attempt_count":1,"dispatch_attempts":0,"response_status":401,"error":"signature verification failed","received_at":"2026-11-26T08:44:00Z","last_attempt_at":"2026-11-26T08:44:00Z","created_at":"2026-11-26T08:44:00Z","raw_body":"{\"action\":\"opened\"}","response_body":"{\"error\":\"invalid signature\"}"}
            """#,
        ]

        static let replayedDelivery = #"""
            {"id":"d4","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.issues.opened","signature_status":"not_required","status":"queued","attempt_count":0,"dispatch_attempts":0,"replayed_from_delivery_id":"d1","received_at":"2026-11-28T09:40:00Z","last_attempt_at":"2026-11-28T09:40:00Z","created_at":"2026-11-28T09:40:00Z"}
            """#

        static let cronPreview = #"{"next_runs":["2026-11-30T02:00:00Z","2026-12-01T02:00:00Z","2026-12-02T02:00:00Z"]}"#
    }
#endif
