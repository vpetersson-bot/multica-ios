#if DEBUG
    import Foundation

    /// Demo responses for connecting channels and installing plugins: every
    /// channel is set up, credentials connect at once, scans stay waiting on
    /// their QR code, and one plugin is installed with a settings form, a
    /// schedule and an MCP hook, next to a published version to install.
    enum DemoConnections {
        static func response(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 4, parts[0] == "api", parts[1] == "workspaces", parts[2] == "ws-1" else { return nil }
            let rest = Array(parts.dropFirst(3))
            if let channel = channelResponse(method: method, rest) { return channel }
            if rest.first == "plugins" { return pluginResponse(method: method, Array(rest.dropFirst())) }
            return nil
        }

        // MARK: Channels

        private static func channelResponse(method: String, _ rest: [String]) -> String? {
            guard let channel = rest.first, channels.contains(channel) else { return nil }
            let tail = rest.dropFirst().joined(separator: "/")
            switch (method, tail) {
            case ("GET", "installations"): return installations[channel]
            case ("POST", "install"), ("POST", "install/byo"):
                return
                    #"{"id":"new-\#(channel)","workspace_id":"ws-1","agent_id":"ag2","status":"active","bot_username":"review_agent_bot"}"#
            case ("POST", "install/begin"):
                return channel == "lark"
                    ? #"{"session_id":"lark-s1","qr_code_url":"https://open.feishu.cn/page/openclaw?user_code=DEMO-CODE","expires_in_seconds":600,"poll_interval_seconds":3}"#
                    : #"{"session_id":"wecom-s1","status":"creating","poll_interval_seconds":2}"#
            case ("GET", _) where tail.hasPrefix("install/"):
                return channel == "lark"
                    ? #"{"status":"pending"}"#
                    : #"{"status":"pending","qr_code_url":"https://work.weixin.qq.com/ai/qc/demo","expires_in_seconds":300,"poll_interval_seconds":2}"#
            case ("POST", "logins"),
                ("POST", _) where tail.hasSuffix("/poll"):
                return
                    #"{"id":"wx-l1","status":"wait","qr_code_url":"https://liteapp.weixin.qq.com/q/demo","expires_at":"2026-11-28T12:00:00Z"}"#
            case ("DELETE", _): return "{}"
            default: return nil
            }
        }

        private static let channels: Set<String> = ["lark", "slack", "dingtalk", "wecom", "telegram", "weixin"]

        private static let installations: [String: String] = [
            "slack":
                #"{"installations":[{"id":"sk1","workspace_id":"ws-1","agent_id":"ag1","status":"active","team_id":"T1","bot_user_id":"B1"}],"configured":true,"install_supported":true}"#,
            "telegram":
                #"{"installations":[{"id":"tg1","workspace_id":"ws-1","agent_id":"ag1","status":"active","bot_username":"acme_coding_bot"}],"configured":true,"install_supported":true}"#,
            "lark": #"{"installations":[],"configured":true,"install_supported":true}"#,
            "dingtalk": #"{"installations":[],"configured":true,"install_supported":true}"#,
            "wecom": #"{"installations":[],"configured":true,"install_supported":true,"scan_install_supported":true}"#,
            "weixin": #"{"installations":[],"configured":true,"install_supported":true}"#,
        ]

        // MARK: Plugins

        private static func pluginResponse(method: String, _ rest: [String]) -> String? {
            let tail = rest.joined(separator: "/")
            switch (method, tail) {
            case ("GET", ""): return #"{"plugins":[\#(releaseNotes)]}"#
            case ("GET", "packages"): return packages
            case ("POST", "packages"): return publishedPackage
            case ("POST", "preview"): return preview
            case ("POST", ""): return triage
            case ("DELETE", _): return "{}"
            case ("GET", _) where tail.hasSuffix("/tools"): return mcpTools
            case ("POST", _) where tail.hasSuffix("/disable"):
                return releaseNotes.replacingOccurrences(of: #""enabled":true"#, with: #""enabled":false"#)
            case ("PUT", _), ("POST", _): return releaseNotes
            default: return nil
            }
        }

        static let releaseNotes = #"""
            {"id":"pl1","plugin_key":"acme.release-notes","name":"Release notes","description":"Drafts release notes when a project completes.","version":"1.2.0","package_version_id":"pv1","enabled":true,
             "granted_scopes":["issues:read","comments:write","net:api.acme.dev"],
             "config_schema":[{"key":"channel","type":"string","label":"Post to","description":"Where the notes go, like #releases.","required":true,"placeholder":"#releases"},
                              {"key":"tone","type":"enum","label":"Tone","required":false,"options":["Plain","Friendly","Formal"]},
                              {"key":"max_items","type":"number","label":"Most changes listed","required":false},
                              {"key":"include_contributors","type":"bool","label":"Thank contributors","required":false},
                              {"key":"template","type":"string","label":"Template","required":false,"multiline":true},
                              {"key":"api_key","type":"secret","label":"Acme API key","required":true}],
             "config":{"channel":"#releases","tone":"Friendly","max_items":20,"include_contributors":true},"configured_secrets":["api_key"],
             "surfaces":[{"key":"notes","type":"issue_panel","name":"Release notes","entry":"panel.html"}],
             "hooks":[{"key":"weekly","name":"Weekly digest","description":"","triggers":["schedule"],"transport":"http","schedule":{"cron":"0 9 * * 1","timezone":"Europe/London","next_run_at":"2026-11-30T09:00:00Z"}},
                      {"key":"changelog","name":"Changelog tools","description":"","triggers":["agent"],"transport":"mcp"}],
             "resources":[],"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-20T00:00:00Z"}
            """#

        static let triage = #"""
            {"id":"pl2","plugin_key":"acme.triage","name":"Triage helper","description":"Suggests labels and owners for new issues.","version":"0.3.0","package_version_id":"pv3","enabled":true,
             "granted_scopes":["issues:read","issues:write"],"config_schema":[],"config":{},"configured_secrets":[],"surfaces":[],"hooks":[],"resources":[],
             "created_at":"2026-11-28T00:00:00Z","updated_at":"2026-11-28T00:00:00Z"}
            """#

        static let packages = #"""
            {"packages":[
             {"id":"pk2","plugin_key":"acme.triage","name":"Triage helper","created_at":"2026-11-25T00:00:00Z",
              "versions":[{"id":"pv3","version":"0.3.0","digest":"9f2c41d0a7be55e1","size_bytes":18211,"published_at":"2026-11-25T00:00:00Z","installed":false}]},
             {"id":"pk1","plugin_key":"acme.release-notes","name":"Release notes","created_at":"2026-10-01T00:00:00Z",
              "versions":[{"id":"pv2","version":"1.3.0","digest":"51ab0c9e33f7d2a4","size_bytes":40960,"published_at":"2026-11-26T00:00:00Z","installed":false},
                          {"id":"pv1","version":"1.2.0","digest":"c03e88a1f4b2d9e7","size_bytes":40211,"published_at":"2026-11-01T00:00:00Z","installed":true}]}]}
            """#

        static let publishedPackage = #"""
            {"id":"pk3","plugin_key":"acme.standup","name":"Standup notes","created_at":"2026-11-28T00:00:00Z",
             "versions":[{"id":"pv4","version":"0.1.0","digest":"77d1e0b2c5a9f3e8","size_bytes":9120,"published_at":"2026-11-28T00:00:00Z","installed":false}]}
            """#

        static let preview = #"""
            {"manifest":{"manifest_version":1,"key":"acme.triage","name":"Triage helper","description":"Suggests labels and owners for new issues.","version":"0.3.0","author":{"name":"Acme Tools"},"scopes":["issues:read","issues:write"],
              "contributes":{"hooks":[{"key":"sweep","name":"Morning sweep","description":"","triggers":["schedule"],"schedule":{"cron":"0 8 * * *","timezone":"UTC"},"transport":{"type":"http","url":"https://triage.acme.dev/hook"}}]}},
             "scopes":["issues:read","issues:write"],"config_schema":[],"version_id":"pv3","version":"0.3.0","digest":"9f2c41d0a7be55e1","installed":false}
            """#

        static let mcpTools = #"""
            {"tools":[{"name":"list_releases","description":"Lists recent releases","schema_digest":"a1","approved":true,"drifted":false},
                      {"name":"draft_notes","description":"Drafts notes for a release","schema_digest":"b2","approved":true,"drifted":true},
                      {"name":"publish_notes","description":"Publishes the notes","schema_digest":"c3","approved":false,"drifted":false}]}
            """#
    }
#endif
