#if DEBUG
    import Foundation

    /// Canned project responses for `-ui-demo`: the list (with an archived
    /// project), and the detail, progress, activity, resources and runtimes
    /// behind the project page. Writes answer with the unchanged project.
    enum DemoProjects {
        static func response(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 2, parts[0] == "api", parts[1] == "projects" || parts[1] == "runtimes" else { return nil }
            if parts[1] == "runtimes" { return method == "GET" ? runtimes : nil }
            if parts.count == 2 { return method == "GET" ? list : projects["p1"] }
            let id = parts[2]
            guard let project = projects[id] else { return nil }
            switch (method, parts.count > 3 ? parts[3] : nil) {
            case ("GET", nil), ("PUT", nil), ("POST", "archive"), ("POST", "restore"): return project
            case ("GET", "progress"): return id == "p1" ? progress : emptyProgress
            case ("GET", "activity"): return id == "p1" ? activity : #"{"entries":[],"next_cursor":null}"#
            case ("GET", "resources"): return id == "p1" ? resources : #"{"resources":[],"total":0}"#
            case ("POST", "resources"): return createdResource
            case ("GET", "members"): return #"{"members":[],"total":0,"manager_id":null}"#
            case (_, "subscription"): return #"{"subscribed":\#(method != "DELETE")}"#
            default: return nil
            }
        }

        static let projects: [String: String] = [
            "p1": #"""
            {"id":"p1","workspace_id":"ws-1","title":"Mobile launch","description":"Ship the **native iOS client**: sign-in, inbox, issues and projects.","icon":"📱","status":"in_progress","priority":"high","visibility":"workspace","lead_type":"member","lead_id":"u1","creator_type":"member","creator_id":"u1","workflow_id":"wf2","start_date":"2026-10-31","due_date":"2026-12-20","issue_count":7,"done_count":1,"resource_count":2,"progress":{"unit":"issues","scope":7,"completed":1,"started":3,"unstarted":3,"cancelled":0,"percent":14},"created_at":"2026-10-31T00:00:00Z","updated_at":"2026-11-28T08:00:00Z","last_activity_at":"2026-11-28T08:40:00Z"}
            """#,
            "p2": #"""
            {"id":"p2","workspace_id":"ws-1","title":"Onboarding revamp","icon":"🚀","status":"planned","priority":"medium","visibility":"private","issue_count":4,"done_count":0,"progress":{"unit":"issues","scope":4,"completed":0,"started":0,"unstarted":4,"cancelled":0,"percent":0},"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-27T08:00:00Z"}
            """#,
            // Private, and the owner is not on its list until they join from Settings.
            "p4": #"""
            {"id":"p4","workspace_id":"ws-1","title":"Payroll migration","icon":"💼","status":"in_progress","priority":"medium","visibility":"private","lead_type":"member","lead_id":"u2","creator_type":"member","creator_id":"u2","issue_count":3,"done_count":1,"progress":{"unit":"issues","scope":3,"completed":1,"started":1,"unstarted":1,"cancelled":0,"percent":33},"created_at":"2026-11-10T00:00:00Z","updated_at":"2026-11-26T08:00:00Z"}
            """#,
            "p3": #"""
            {"id":"p3","workspace_id":"ws-1","title":"Legacy web app","icon":"🗄️","status":"completed","priority":"low","visibility":"workspace","issue_count":9,"done_count":9,"progress":{"unit":"issues","scope":9,"completed":9,"started":0,"unstarted":0,"cancelled":0,"percent":100},"archived_at":"2026-11-20T10:00:00Z","archived_by_type":"member","archived_by_id":"u2","created_at":"2026-06-01T00:00:00Z","updated_at":"2026-11-20T10:00:00Z"}
            """#,
        ]

        static var list: String {
            let rows = ["p1", "p2", "p3"].compactMap { projects[$0] }
            return #"{"projects":[\#(rows.joined(separator: ","))],"total":\#(rows.count)}"#
        }

        static let progress = #"""
            {"progress":{"unit":"issues","scope":7,"completed":1,"started":3,"unstarted":3,"cancelled":0,"percent":14},
             "by_assignee":[
              {"assignee_type":"member","assignee_id":"u1","scope":3,"completed":1,"started":1},
              {"assignee_type":"agent","assignee_id":"ag1","scope":2,"completed":0,"started":1},
              {"assignee_type":"agent","assignee_id":"ag2","scope":1,"completed":0,"started":1},
              {"assignee_type":"member","assignee_id":"u2","scope":1,"completed":0,"started":0}],
             "by_label":[
              {"label_id":"l1","scope":3,"completed":1,"started":2},
              {"label_id":"l2","scope":2,"completed":0,"started":1},
              {"label_id":null,"scope":3,"completed":0,"started":1}],
             "history":[
              {"date":"2026-10-31","scope":3,"started":1,"completed":0},
              {"date":"2026-11-07","scope":4,"started":1,"completed":0},
              {"date":"2026-11-14","scope":5,"started":2,"completed":0},
              {"date":"2026-11-21","scope":6,"started":2,"completed":1},
              {"date":"2026-11-28","scope":7,"started":3,"completed":1}],
             "forecast":{"completion_date":"2027-01-09","weekly_velocity":0.9}}
            """#

        static let emptyProgress = #"""
            {"progress":{"unit":"issues","scope":0,"completed":0,"started":0,"unstarted":0,"cancelled":0,"percent":0},"by_assignee":[],"by_label":[],"history":[],"forecast":null}
            """#

        static let activity = #"""
            {"entries":[
             {"id":"pa1","issue_id":"i2","issue_identifier":"ACME-2","issue_title":"Inbox swipe actions feel sluggish","issue_status":"in_progress","actor_type":"agent","actor_id":"ag1","action":"status_changed","details":{"from":"todo","to":"in_progress"},"created_at":"2026-11-28T08:40:00Z"},
             {"id":"pa2","issue_id":"i3","issue_identifier":"ACME-3","issue_title":"Design the issue detail screen","issue_status":"in_review","actor_type":"member","actor_id":"u1","action":"status_changed","details":{"from":"in_progress","to":"in_review"},"created_at":"2026-11-27T11:00:00Z"},
             {"id":"pa3","issue_id":"i7","issue_identifier":"ACME-7","issue_title":"Stripe webhook retries","issue_status":"blocked","actor_type":"agent","actor_id":"ag2","action":"priority_changed","details":{"from":"medium","to":"high"},"created_at":"2026-11-26T15:00:00Z"},
             {"id":"pa4","issue_id":"i1","issue_identifier":"ACME-1","issue_title":"Ship sign-in with one-time codes","issue_status":"done","actor_type":"member","actor_id":"u1","action":"status_changed","details":{"from":"in_review","to":"done"},"created_at":"2026-11-21T09:00:00Z"},
             {"id":"pa5","issue_id":"i6","issue_identifier":"ACME-6","issue_title":"Write onboarding copy","issue_status":"backlog","actor_type":"member","actor_id":"u2","action":"created","details":{},"created_at":"2026-11-20T09:00:00Z"},
             {"id":"pa6","issue_id":"i5","issue_identifier":"ACME-5","issue_title":"Workspace switcher on iPad","issue_status":"todo","actor_type":"member","actor_id":"u1","action":"created","details":{},"created_at":"2026-11-20T08:00:00Z"}],
             "next_cursor":null}
            """#

        static let resources = #"""
            {"resources":[
             {"id":"r1","project_id":"p1","workspace_id":"ws-1","resource_type":"github_repo","resource_ref":{"url":"https://github.com/acme/multica-ios","ref":"main"},"label":null,"position":0,"created_at":"2026-11-01T00:00:00Z","created_by":"u1"},
             {"id":"r2","project_id":"p1","workspace_id":"ws-1","resource_type":"local_directory","resource_ref":{"local_path":"/Users/dana/src/multica-ios","daemon_id":"d1","execution_mode":"worktree"},"label":"multica-ios","position":1,"created_at":"2026-11-02T00:00:00Z","created_by":"u1"}],"total":2}
            """#

        static let createdResource = #"""
            {"id":"r3","project_id":"p1","workspace_id":"ws-1","resource_type":"github_repo","resource_ref":{"url":"https://github.com/acme/docs"},"label":null,"position":2,"created_at":"2026-11-28T09:00:00Z","created_by":"u1"}
            """#

        static let runtimes = #"""
            [{"id":"rt1","workspace_id":"ws-1","daemon_id":"d1","name":"Claude (studio.local)","runtime_mode":"local","provider":"claude","status":"online","device_info":"studio.local · macOS 26"},
             {"id":"rt2","workspace_id":"ws-1","daemon_id":"d2","name":"Codex (build-box)","runtime_mode":"local","provider":"codex","status":"offline","device_info":""}]
            """#
    }
#endif
