#if DEBUG
    import Foundation

    /// Canned Work-tab responses for `-ui-demo`: the issue-table query (with a
    /// small evaluator for the filters the demo exercises), saved views, pins and search.
    enum DemoWork {
        static func response(method: String, path: String, body: Data?) -> String? {
            switch (method, path) {
            case ("POST", "/api/issues/table/groups"): return groups(query(body))
            case ("POST", "/api/issues/table/rows"): return rows(body)
            case ("GET", "/api/issue-views"): return "[\(savedView),\(DemoSavedViews.conditionsView)]"
            case ("POST", "/api/issue-views"): return savedView
            case ("GET", "/api/pins"): return pins
            case ("POST", "/api/pins"): return #"{"id":"pin-new","item_type":"issue","item_id":"i1","position":9}"#
            case ("PUT", "/api/pins/reorder"): return "{}"
            case ("GET", "/api/issues/search"): return #"{"issues":[\#(DemoData.issues[3].dropLast()),"match_source":"title"}]}"#
            case ("GET", "/api/projects/search"): return #"{"projects":[]}"#
            default: break
            }
            if method == "PATCH", path.hasPrefix("/api/issue-views/") {
                return path.hasSuffix("/v2") ? DemoSavedViews.conditionsView : savedView
            }
            if method == "DELETE", path.hasPrefix("/api/pins/") || path.hasPrefix("/api/issue-views/") { return "{}" }
            return nil
        }

        static let savedView = #"""
            {"id":"v1","workspace_id":"ws-1","owner_id":"u1","name":"Urgent bugs","scope_type":"workspace","visibility":"workspace","definition_version":1,"query":{"priorityFilters":["urgent","high"],"labelFilters":["l2"]},"display":{"viewMode":"board"},"revision":1,"created_at":"2026-11-20T09:00:00Z","updated_at":"2026-11-20T09:00:00Z"}
            """#

        static let pins = #"""
            [{"id":"pin1","item_type":"view","item_id":"v1","position":1},{"id":"pin2","item_type":"issue","item_id":"i3","position":2}]
            """#

        private static let order = ["backlog", "todo", "in_progress", "in_review", "blocked", "done", "cancelled"]

        private static var allIssues: [[String: Any]] {
            DemoData.issues.compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        }

        private static func json(_ body: Data?) -> [String: Any] {
            body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        }

        private static func query(_ body: Data?) -> [String: Any] { json(body)["query"] as? [String: Any] ?? [:] }

        /// Applies the filters the demo uses: status, priority, assignee, label, running work, relations and search.
        private static func matching(_ query: [String: Any]) -> [[String: Any]] {
            let filters = query["filters"] as? [String: Any] ?? [:]
            let negate = Set(filters["negate"] as? [String] ?? [])
            func test(_ field: String, _ matches: Bool) -> Bool { negate.contains(field) ? !matches : matches }
            let search = (query["search"] as? String)?.lowercased() ?? ""
            return allIssues.filter { issue in
                let status = issue["status"] as? String ?? ""
                let priority = issue["priority"] as? String ?? ""
                let assignee = issue["assignee_id"] as? String ?? ""
                let labels = (issue["labels"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
                if let values = filters["statuses"] as? [String], !test("statuses", values.contains(status)) { return false }
                if let values = filters["priorities"] as? [String], !test("priorities", values.contains(priority)) { return false }
                if let values = filters["assignees"] as? [[String: Any]],
                    !test("assignees", values.contains { $0["id"] as? String == assignee })
                {
                    return false
                }
                if let values = filters["label_ids"] as? [String], !test("label_ids", !Set(values).isDisjoint(with: labels)) {
                    return false
                }
                if let working = filters["working_issue_ids"] as? [String], !working.contains(issue["id"] as? String ?? "") { return false }
                if let relations = filters["relations"] as? [String] {
                    let mine = relations.contains("assigned") && assignee == "u1"
                    let subscribed = relations.contains("subscribed") && ["i3", "i4"].contains(issue["id"] as? String ?? "")
                    let agents = relations.contains("my_agents") && assignee.hasPrefix("ag")
                    if !(mine || subscribed || agents) { return false }
                }
                if !DemoSavedViews.matches(issue, filters: filters) { return false }
                if !search.isEmpty {
                    let text = "\(issue["title"] as? String ?? "") \(issue["identifier"] as? String ?? "")".lowercased()
                    if !text.contains(search) { return false }
                }
                return true
            }
        }

        private static func groups(_ query: [String: Any]) -> String {
            let issues = matching(query)
            // Like the server, only statuses that hold matching issues get a group.
            let groups = order.compactMap { status -> String? in
                let count = issues.filter { $0["status"] as? String == status }.count
                guard count > 0 else { return nil }
                return #"{"key":"status:\#(status)","value":{"kind":"status","status":"\#(status)"},"count":\#(count)}"#
            }
            return #"{"query_fingerprint":"demo","total":\#(issues.count),"groups":[\#(groups.joined(separator: ","))],"next_cursor":null}"#
        }

        private static func rows(_ body: Data?) -> String {
            let request = json(body)
            let status = (request["group_key"] as? String)?.replacingOccurrences(of: "status:", with: "")
            let issues = matching(request["query"] as? [String: Any] ?? [:]).filter { status == nil || $0["status"] as? String == status }
            let rows = issues.compactMap { issue -> String? in
                guard let data = try? JSONSerialization.data(withJSONObject: issue) else { return nil }
                return #"{"issue":\#(String(decoding: data, as: UTF8.self)),"direct_child_count":0}"#
            }
            return
                #"{"query_fingerprint":"demo","group_key":null,"parent_id":null,"total":\#(rows.count),"rows":[\#(rows.joined(separator: ","))],"branch_total":\#(rows.count),"next_cursor":null}"#
        }
    }
#endif
