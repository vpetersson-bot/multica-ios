#if DEBUG
    import Foundation

    /// Demo responses for a project's workflow switch (dry run and apply) and
    /// for the owner's private-project list and join.
    enum DemoProjectAccess {
        static func response(method: String, path: String, body: Data?) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 3, parts[0] == "api", parts[1] == "projects" else { return nil }
            switch (method, parts.count, parts.count > 3 ? parts[3] : nil) {
            case ("GET", 3, nil) where parts[2] == "private": return privateProjects
            case ("POST", 4, "join"): return DemoProjects.projects[parts[2]]
            case ("POST", 4, "workflow"): return workflowSwitch(projectID: parts[2], body: body)
            default: return nil
            }
        }

        static let privateProjects = #"""
            {"projects":[
             {"id":"p2","title":"Onboarding revamp","icon":"🚀","lead_type":null,"lead_id":null,"created_at":"2026-11-01T00:00:00Z","archived_at":null,"is_member":true,
              "members":[{"user_id":"u1","name":"Dana Designer","email":"dana@example.com","avatar_url":null}]},
             {"id":"p4","title":"Payroll migration","icon":"💼","lead_type":"member","lead_id":"u2","created_at":"2026-11-10T00:00:00Z","archived_at":null,"is_member":false,
              "members":[{"user_id":"u2","name":"Sam Engineer","email":"sam@example.com","avatar_url":null}]}],"total":2}
            """#

        /// A dry run moves the in-progress and blocked issues; applying answers with the project on its new workflow.
        static func workflowSwitch(projectID: String, body: Data?) -> String? {
            let request = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            if request["dry_run"] as? Bool == true {
                return #"""
                    {"dry_run":true,"plan":{"required":[{"status_key":"in_progress","issue_count":1,"suggested_status_key":"todo"},
                     {"status_key":"blocked","issue_count":1,"suggested_status_key":"todo"}],
                     "unchanged":[{"status_key":"todo","issue_count":2},{"status_key":"in_review","issue_count":1},{"status_key":"done","issue_count":1}],
                     "total_issues":6,"affected_issues":2}}
                    """#
            }
            guard let json = DemoProjects.projects[projectID],
                var project = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            else { return nil }
            project["workflow_id"] = request["workflow_id"] ?? NSNull()
            let moved = (request["status_mapping"] as? [String: Any])?.count ?? 0
            guard let data = try? JSONSerialization.data(withJSONObject: ["project": project, "updated_issues": moved]) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
    }
#endif
