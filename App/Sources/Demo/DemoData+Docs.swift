#if DEBUG
    import Foundation

    /// Canned Docs for `-ui-demo` (the `docs_v1` flag is in `DemoSettings`
    /// with the other server flags): a small folder tree, doc bodies, version history and search.
    enum DemoDocs {
        static func response(method: String, path: String) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 2, parts[0] == "api", parts[1] == "docs" || parts[1] == "doc-folders" else { return nil }
            if parts[1] == "doc-folders" { return method == "DELETE" ? "{}" : folders[0] }
            if parts.count == 2 { return method == "GET" ? tree : doc("d9", title: "Untitled", folder: nil, content: "") }
            if parts[2] == "search" { return search }
            let id = parts[2]
            guard let entry = docs[id] else { return nil }
            switch (method, parts.count > 3 ? parts[3] : nil, parts.count > 4 ? parts[4] : nil) {
            case ("GET", nil, _), ("PATCH", nil, _): return doc(id, title: entry.title, folder: entry.folder, content: entry.content)
            case ("POST", "move", _): return summary(id, title: entry.title, folder: entry.folder)
            case ("GET", "versions", nil): return versions
            case ("GET", "versions", let number?): return version(Int(number) ?? 1, content: entry.content)
            case ("POST", "collab-ticket", _): return DemoDocComments.ticket
            case (_, "comments", _): return DemoDocComments.response(method: method, docID: id, parts: Array(parts.dropFirst(4)))
            default: return nil
            }
        }

        struct Entry {
            var title: String
            var folder: String?
            var content: String
        }

        static let docs: [String: Entry] = [
            "d1": Entry(
                title: "Welcome to Acme Docs", folder: nil,
                content:
                    "Everything the team and its agents need to know, in one place.\\n\\n## Start here\\n\\n- Read the **iOS release checklist** before shipping\\n- Agents follow the `Deploy runbook`\\n\\n> Docs keep every version, so edit freely."
            ),
            "d2": Entry(
                title: "iOS release checklist", folder: "f1",
                content:
                    "## Before TestFlight\\n\\n1. Bump the build number\\n2. Run the UI test matrix\\n3. Check screenshots on iPhone and iPad\\n\\n## After release\\n\\n- Watch crash reports for a day"
            ),
            "d3": Entry(
                title: "Deploy runbook", folder: "f2",
                content: "## Deploy\\n\\nMerge to `main`, then watch the pipeline.\\n\\n## Roll back\\n\\nRevert the merge and redeploy."
            ),
            "d4": Entry(title: "Roadmap", folder: "f3", content: "## Q1\\n\\n- Native iOS client\\n- Docs on mobile"),
        ]

        static let folders = [
            folder("f1", "Engineering", parent: nil),
            folder("f2", "Runbooks", parent: "f1"),
            folder("f3", "Product", parent: nil),
        ]

        static func folder(_ id: String, _ title: String, parent: String?) -> String {
            let parentValue = parent.map { #""\#($0)""# } ?? "null"
            return
                #"{"id":"\#(id)","workspace_id":"ws-1","parent_id":\#(parentValue),"title":"\#(title)","created_by_type":"member","created_by_id":"u1","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}"#
        }

        static func summary(_ id: String, title: String, folder: String?) -> String {
            let folderValue = folder.map { #""\#($0)""# } ?? "null"
            let byAgent = id == "d3"
            return
                #"{"id":"\#(id)","workspace_id":"ws-1","folder_id":\#(folderValue),"title":"\#(title)","revision":4,"version_count":3,"created_by_type":"member","created_by_id":"u1","updated_by_type":"\#(byAgent ? "agent" : "member")","updated_by_id":"\#(byAgent ? "ag1" : "u1")","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-28T07:30:00Z"}"#
        }

        static func doc(_ id: String, title: String, folder: String?, content: String) -> String {
            String(summary(id, title: title, folder: folder).dropLast()) + #","content":"\#(content)"}"#
        }

        static var tree: String {
            let rows = ["d1", "d2", "d3", "d4"].compactMap { id in docs[id].map { summary(id, title: $0.title, folder: $0.folder) } }
            return #"{"folders":[\#(folders.joined(separator: ","))],"docs":[\#(rows.joined(separator: ","))]}"#
        }

        static let versions = #"""
            {"versions":[
             {"doc_id":"d","number":3,"title":"Current","author_type":"agent","author_id":"ag1","message":"Tightened the wording","action":"edit","contributors":[{"type":"agent","id":"ag1"},{"type":"member","id":"u1"}],"created_at":"2026-11-28T07:00:00Z","updated_at":"2026-11-28T07:30:00Z"},
             {"doc_id":"d","number":2,"title":"Second draft","author_type":"member","author_id":"u2","message":"","action":"edit","contributors":[],"created_at":"2026-11-20T10:00:00Z","updated_at":"2026-11-20T10:20:00Z"},
             {"doc_id":"d","number":1,"title":"First draft","author_type":"member","author_id":"u1","message":"","action":"create","contributors":[],"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}]}
            """#

        static func version(_ number: Int, content: String) -> String {
            let body = number == 3 ? content : "## Draft \(number)\\n\\nAn earlier version of this doc."
            return
                #"{"doc_id":"d","number":\#(number),"title":"Version \#(number)","author_type":"member","author_id":"u1","message":"","action":"edit","contributors":[],"content":"\#(body)","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}"#
        }

        static var search: String {
            let hit = String(summary("d3", title: "Deploy runbook", folder: "f2").dropLast())
            return #"{"docs":[\#(hit),"match_source":"content","matched_snippet":"Merge to main, then watch the pipeline."}]}"#
        }
    }
#endif
