#if DEBUG
    import Foundation

    /// Demo answers for the editable issue detail: sub-issues in stages,
    /// custom properties, attachments and subscribers.
    enum DemoIssueEditing {
        static func response(method: String, path: String) -> String? {
            switch (method, path) {
            case ("GET", "/api/properties"): return properties
            case ("GET", "/api/issues/search"): return #"{"issues":[\#(DemoData.issues[3]),\#(DemoData.issues[6])]}"#
            default: break
            }
            guard path.hasPrefix("/api/issues/") else { return nil }
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 4 else { return nil }
            switch (method, parts[3]) {
            case ("GET", "children"): return parts[2] == "i3" ? children : #"{"issues":[]}"#
            case ("GET", "subscribers"): return #"[{"issue_id":"\#(parts[2])","user_type":"member","user_id":"u1","reason":"creator"}]"#
            case ("GET", "attachments"): return parts[2] == "i3" ? attachments : "[]"
            case ("POST", "labels"), ("DELETE", "labels"): return #"{"labels":[\#(DemoData.labelIOS)]}"#
            default: return nil
            }
        }

        static let properties = #"""
            {"properties":[
             {"id":"prop-platform","name":"Platform","type":"select","config":{"options":[{"id":"opt-ios","name":"iOS","color":"#3b82f6"},{"id":"opt-ipad","name":"iPadOS","color":"#8b5cf6"}]},"position":1,"archived":false},
             {"id":"prop-estimate","name":"Estimate","type":"number","config":{},"position":2,"archived":false},
             {"id":"prop-design","name":"Design reviewed","type":"checkbox","config":{},"position":3,"archived":false}],"total":3}
            """#

        static let children = #"""
            {"issues":[
             {"id":"i31","workspace_id":"ws-1","number":31,"identifier":"ACME-31","title":"Property chips as menus","status":"done","priority":"medium","creator_type":"member","creator_id":"u1","parent_issue_id":"i3","stage":1,"assignee_type":"agent","assignee_id":"ag1","created_at":"2026-11-21T09:00:00Z","updated_at":"2026-11-27T09:00:00Z"},
             {"id":"i32","workspace_id":"ws-1","number":32,"identifier":"ACME-32","title":"Markdown toolbar above the keyboard","status":"in_progress","priority":"high","creator_type":"member","creator_id":"u1","parent_issue_id":"i3","stage":1,"assignee_type":"member","assignee_id":"u1","created_at":"2026-11-21T09:05:00Z","updated_at":"2026-11-28T07:00:00Z"},
             {"id":"i33","workspace_id":"ws-1","number":33,"identifier":"ACME-33","title":"Mention picker for comments","status":"todo","priority":"medium","creator_type":"member","creator_id":"u1","parent_issue_id":"i3","stage":2,"created_at":"2026-11-21T09:10:00Z","updated_at":"2026-11-21T09:10:00Z"}]}
            """#

        static let attachments = #"""
            [{"id":"at1","filename":"detail-layout.png","url":"/api/attachments/at1/download","content_type":"image/png","size_bytes":48213,"created_at":"2026-11-27T10:00:00Z"},
             {"id":"at2","filename":"spec.pdf","url":"/api/attachments/at2/download","content_type":"application/pdf","size_bytes":231000,"created_at":"2026-11-27T10:05:00Z"}]
            """#
    }
#endif
