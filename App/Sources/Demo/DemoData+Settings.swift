#if DEBUG
    import Foundation

    /// Demo responses behind the settings pages: tokens, notification
    /// preferences, invitations and links, statuses and workflows,
    /// properties, quick actions, and the Connections pages.
    enum DemoSettings {
        static func response(method: String, path: String) -> String? {
            switch (method, path) {
            case ("GET", "/api/config"):
                return #"{"feature_flags":{"plugins_v1":true,"billing_workspace_subscriptions":true,"docs_v1":true}}"#
            case ("GET", "/api/notification-preferences"): return #"{"workspace_id":"ws-1","preferences":{"reactions":"muted"}}"#
            case ("GET", "/api/tokens"): return tokens
            case ("GET", "/api/workspaces/ws-1/invitations"): return invitations
            case ("GET", "/api/workspaces/ws-1/share-links"): return shareLinks
            case ("GET", "/api/issue-statuses"): return statuses
            case ("GET", "/api/issue-workflows"): return workflows
            case ("GET", "/api/properties"): return properties
            case ("GET", "/api/quick-actions"): return quickActions
            case ("GET", "/api/workspaces/ws-1/github/installations"): return gitHub
            case ("GET", "/api/workspaces/ws-1/mcp-servers"): return mcpServers
            case ("GET", "/api/workspaces/ws-1/plugins"): return plugins
            case ("GET", "/api/cloud-subscriptions/summary"): return billing
            default: break
            }
            let parts = path.split(separator: "/").map(String.init)
            if method == "GET", parts.count == 5, parts[1] == "workspaces", parts[4] == "installations" {
                return parts[3] == "slack" ? slack : #"{"installations":[],"configured":\#(parts[3] == "telegram")}"#
            }
            return nil
        }

        static let tokens = #"""
            [{"id":"t1","name":"Laptop CLI","token_prefix":"mul_7f3a","expires_at":"2027-02-20T00:00:00Z","last_used_at":"2026-11-28T07:00:00Z","created_at":"2026-11-20T00:00:00Z"},
             {"id":"t2","name":"CI deploys","token_prefix":"mul_c91e","expires_at":null,"last_used_at":null,"created_at":"2026-10-02T00:00:00Z"}]
            """#

        static let invitations = #"""
            [{"id":"inv1","workspace_id":"ws-1","invitee_email":"alex@example.com","role":"member","status":"pending","created_at":"2026-11-26T00:00:00Z","expires_at":"2026-12-03T00:00:00Z"}]
            """#

        static let shareLinks = #"""
            [{"id":"sl1","workspace_id":"ws-1","code":"join-acme-42","role":"member","expires_at":"2026-12-05T12:00:00Z","max_uses":null,"use_count":3,"is_active":true,"created_at":"2026-11-28T00:00:00Z"}]
            """#

        static let statuses = #"""
            {"statuses":[
             {"id":"st1","key":"backlog","name":"Backlog","category":"unstarted","color":"#94a3b8","icon":"dotted","is_system":true,"position":1},
             {"id":"st2","key":"todo","name":"Todo","category":"unstarted","color":"#64748b","icon":"circle","is_system":true,"position":2},
             {"id":"st3","key":"in_progress","name":"In Progress","category":"started","color":"#f59e0b","icon":"half","is_system":true,"position":3},
             {"id":"st4","key":"in_review","name":"In Review","category":"started","color":"#8b5cf6","icon":"three_quarters","is_system":true,"position":4},
             {"id":"st5","key":"blocked","name":"Blocked","category":"started","color":"#ef4444","icon":"slash","is_system":true,"position":5},
             {"id":"st6","key":"done","name":"Done","category":"done","color":"#22c55e","icon":"check","is_system":true,"position":6},
             {"id":"st7","key":"cancelled","name":"Cancelled","category":"closed","color":"#6b7280","icon":"cross","is_system":true,"position":7}],
             "categories":["unstarted","started","done","closed"],"total":7}
            """#

        static let workflows = #"""
            {"workflows":[
             {"id":"wf1","workspace_id":"ws-1","name":"Default","description":"","is_default":true,"owner_id":null,"project_ids":[],
              "steps":[{"status_key":"backlog","handler":{"type":"none"},"instructions":""},
                       {"status_key":"todo","handler":{"type":"agent","id":"ag1"},"instructions":"Implement the issue and open a pull request.","next_status_key":"in_review"},
                       {"status_key":"in_progress","handler":{"type":"none"},"instructions":""},
                       {"status_key":"in_review","handler":{"type":"agent","id":"ag2"},"instructions":"Review the pull request.","next_status_key":"done","back_status_key":"todo"},
                       {"status_key":"done","handler":{"type":"none"},"instructions":""},
                       {"status_key":"cancelled","handler":{"type":"none"},"instructions":""}]},
             {"id":"wf2","workspace_id":"ws-1","name":"Design review","description":"Mockups go through the design lead","is_default":false,"owner_id":"u1","project_ids":["p1"],
              "steps":[{"status_key":"todo","handler":{"type":"member","id":"u1"},"instructions":""},
                       {"status_key":"in_review","handler":{"type":"project_lead"},"instructions":""},
                       {"status_key":"done","handler":{"type":"none"},"instructions":""},
                       {"status_key":"cancelled","handler":{"type":"none"},"instructions":""}]}],"total":2}
            """#

        /// The one property catalog for demo mode: Settings lists it and issue
        /// detail edits it (the Platform values on ACME-3 refer to it).
        static let properties = #"""
            {"properties":[
             {"id":"prop-platform","workspace_id":"ws-1","name":"Platform","type":"select","config":{"options":[{"id":"opt-ios","name":"iOS","color":"#3b82f6"},{"id":"opt-ipad","name":"iPadOS","color":"#8b5cf6"}]},"position":1,"archived":false,"usage_count":3},
             {"id":"prop-estimate","workspace_id":"ws-1","name":"Estimate","type":"number","config":{},"position":2,"archived":false,"usage_count":2},
             {"id":"prop-design","workspace_id":"ws-1","name":"Design reviewed","type":"checkbox","config":{},"position":3,"archived":false,"usage_count":1},
             {"id":"pr1","workspace_id":"ws-1","name":"Effort","type":"select","config":{"options":[{"id":"o1","name":"Small","color":"#22c55e"},{"id":"o2","name":"Large","color":"#ef4444"}]},"position":4,"archived":false,"usage_count":4},
             {"id":"pr2","workspace_id":"ws-1","name":"Customer","type":"text","config":{},"position":5,"archived":false,"usage_count":1}],"total":5}
            """#

        static let quickActions = #"""
            {"quick_actions":[
             {"id":"qa1","name":"Write tests","description":"Cover the change with unit tests","assignee_type":"agent","assignee_id":"ag1","prompt":"Add unit tests for this change.","visibility":"public","status":"active","use_count":12,"created_by_id":"u1","target_name":"Coding Agent","target_public":true,"target_missing":false},
             {"id":"qa2","name":"Summarise","description":"","assignee_type":"","assignee_id":"","prompt":"Summarise the discussion so far.","visibility":"private","status":"active","use_count":3,"created_by_id":"u1","target_public":false,"target_missing":false}]}
            """#

        static let gitHub = #"""
            {"installations":[{"id":"gh1","workspace_id":"ws-1","account_login":"acme","account_type":"Organization","account_avatar_url":null,"created_at":"2026-11-01T00:00:00Z","connected_by":"Dana Designer"}],"configured":true,"can_manage":true}
            """#

        static let slack = #"""
            {"installations":[{"id":"sk1","workspace_id":"ws-1","agent_id":"ag1","status":"active","team_id":"T1","bot_user_id":"B1"}],"configured":true,"install_supported":true}
            """#

        static let mcpServers = #"""
            [{"id":"mcp1","workspace_id":"ws-1","name":"linear","transport":"http","enabled":true,"agent_count":2},
             {"id":"mcp2","workspace_id":"ws-1","name":"postgres","transport":"stdio","enabled":false,"agent_count":0}]
            """#

        static let plugins = #"""
            {"plugins":[{"id":"pl1","plugin_key":"acme.release-notes","name":"Release notes","description":"Drafts release notes when a project completes.","version":"1.2.0","enabled":true,"granted_scopes":["issues:read","comments:write"]}]}
            """#

        static let billing = #"""
            {"entitlement":{"workspace_id":"ws-1","plan":"team","status":"active","seats":10,"current_period_end":"2026-12-28T00:00:00Z","version":1},
             "billing_interval":"month","human_members":2,"cancel_at_period_end":false,"available_actions":{"portal":true}}
            """#
    }
#endif
