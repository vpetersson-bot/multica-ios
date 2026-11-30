#if DEBUG
    import Foundation

    /// Canned runtime sharing and custom runtime responses for `-ui-demo`: a
    /// public runtime, one shared with a member, and a custom runtime with its
    /// profile. Writes answer with a plausible saved record.
    enum DemoRuntimes {
        static func response(method: String, path: String, body: Data?) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 2, parts[0] == "api" else { return nil }
            if parts[1] == "workspaces", parts.count >= 4, parts[3] == "runtime-profiles" {
                return profilesResponse(method: method, parts: parts, body: body)
            }
            guard parts[1] == "runtimes" else { return nil }
            switch (method, parts.count) {
            case ("GET", 2): return runtimes
            case ("PATCH", 3): return updatedRuntime(id: parts[2], body: body)
            case ("POST", 4) where parts[3] == "revoke-workspace-access":
                return #"{"runtime":\#(runtime(parts[2]) ?? "null"),"agents_unbound":0,"tasks_cancelled":0,"autopilots_paused":0}"#
            default: return nil
            }
        }

        static let runtimeRows = [
            "rt1":
                #"{"id":"rt1","workspace_id":"ws-1","daemon_id":"d1","name":"Claude (studio.local)","runtime_mode":"local","provider":"claude","status":"online","device_info":"studio.local · macOS 26","owner_id":"u1","visibility":"public","shared_with":[],"metadata":{"cli_version":"0.9.4"},"max_concurrent_tasks":4,"last_seen_at":"2026-11-28T09:00:00Z"}"#,
            "rt2":
                #"{"id":"rt2","workspace_id":"ws-1","daemon_id":"d2","name":"Codex (build-box)","runtime_mode":"local","provider":"codex","status":"offline","device_info":"","owner_id":"u2","visibility":"private","shared_with":["u1"],"metadata":{},"last_seen_at":"2026-11-26T18:00:00Z"}"#,
            "rt3":
                #"{"id":"rt3","workspace_id":"ws-1","daemon_id":"d1","name":"Claude Sandbox (studio.local)","runtime_mode":"local","provider":"claude","status":"online","device_info":"studio.local · macOS 26","owner_id":"u1","visibility":"private","shared_with":["u2"],"profile_id":"prof1","metadata":{"cli_version":"0.9.4"},"last_seen_at":"2026-11-28T09:00:00Z"}"#,
        ]

        static var runtimes: String { "[\(["rt1", "rt3", "rt2"].compactMap { runtimeRows[$0] }.joined(separator: ","))]" }

        static func runtime(_ id: String) -> String? { runtimeRows[id] }

        /// Echoes the access change onto the stored row.
        static func updatedRuntime(id: String, body: Data?) -> String? {
            guard let row = runtimeRows[id], var object = try? JSONSerialization.jsonObject(with: Data(row.utf8)) as? [String: Any] else {
                return nil
            }
            if let body, let patch = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                for key in ["visibility", "shared_with", "custom_name"] where patch[key] != nil { object[key] = patch[key] }
            }
            guard let data = try? JSONSerialization.data(withJSONObject: object) else { return row }
            return String(decoding: data, as: UTF8.self)
        }

        static let profile =
            #"{"id":"prof1","workspace_id":"ws-1","daemon_id":"d1","display_name":"Claude Sandbox","protocol_family":"claude","runtime_type":"claude","command_name":"claude-sandbox","description":"Claude Code in a read-only sandbox for reviews.","fixed_args":["--permission-mode","plan","--add-dir","~/Reviews"],"visibility":"workspace","created_by":"u1","enabled":true,"created_at":"2026-11-10T09:00:00Z","updated_at":"2026-11-20T09:00:00Z"}"#

        static let disabledProfile =
            #"{"id":"prof2","workspace_id":"ws-1","daemon_id":"d2","display_name":"Codex Nightly","protocol_family":"codex","runtime_type":"codex","command_name":"codex-nightly","description":null,"fixed_args":["--profile","nightly"],"visibility":"workspace","created_by":"u2","enabled":false,"created_at":"2026-10-10T09:00:00Z","updated_at":"2026-10-20T09:00:00Z"}"#

        static func profilesResponse(method: String, parts: [String], body: Data?) -> String? {
            switch (method, parts.count) {
            case ("GET", 4): return #"{"runtime_profiles":[\#(profile),\#(disabledProfile)]}"#
            case ("GET", 5): return parts[4] == "prof2" ? disabledProfile : profile
            case ("POST", 4), ("PATCH", 5):
                guard var object = try? JSONSerialization.jsonObject(with: Data(profile.utf8)) as? [String: Any] else { return nil }
                if method == "POST" { object["id"] = "prof-new" }
                if let body, let fields = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                    for (key, value) in fields { object[key] = value }
                }
                guard let data = try? JSONSerialization.data(withJSONObject: object) else { return profile }
                return String(decoding: data, as: UTF8.self)
            case ("DELETE", 5): return ""
            default: return nil
            }
        }
    }
#endif
