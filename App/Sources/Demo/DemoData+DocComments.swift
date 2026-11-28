#if DEBUG
    import Foundation

    /// Canned doc discussions for `-ui-demo`. Live editing is off in the demo,
    /// as on a server without the collaboration service.
    enum DemoDocComments {
        /// `parts` follows `/api/docs/{id}/comments`: empty, or a comment id and an action.
        static func response(method: String, docID: String, parts: [String]) -> String? {
            switch (method, parts.first, parts.count > 1 ? parts[1] : nil) {
            case ("GET", nil, _):
                return docID == "d1" ? #"{"comments":[\#(welcomeThread.joined(separator: ","))]}"# : #"{"comments":[]}"#
            case ("POST", nil, _):
                return comment(
                    "c-new", doc: docID, parent: nil, author: "u1", content: "Thanks, noted.",
                    quote: "Docs keep every version, so edit freely.",
                    minute: 30)
            case ("POST", let id?, "resolve"):
                return comment(
                    "c1", doc: docID, parent: nil, author: "u2", content: rootContent, quote: rootQuote, minute: 0, resolved: id == "c1")
            case ("POST", _, "reopen"):
                return comment("c1", doc: docID, parent: nil, author: "u2", content: rootContent, quote: rootQuote, minute: 0)
            case ("DELETE", _, _):
                return "{}"
            default:
                return nil
            }
        }

        /// What `POST /collab-ticket` answers without the collaboration service.
        static let ticket = #"{"enabled":false}"#

        static let rootQuote = "Read the iOS release checklist before shipping"
        static let rootContent = "Should this link to the checklist doc?"

        static let welcomeThread = [
            comment("c1", doc: "d1", parent: nil, author: "u2", content: rootContent, quote: rootQuote, minute: 0),
            comment("c2", doc: "d1", parent: "c1", author: "u1", content: "Yes, I'll add a mention.", quote: "", minute: 5),
            comment(
                "c3", doc: "d1", parent: nil, author: "u1", content: "Agreed, history makes this safe.",
                quote: "Docs keep every version, so edit freely.", minute: 10, resolved: true),
        ]

        static func comment(
            _ id: String, doc: String, parent: String?, author: String, content: String, quote: String, minute: Int, resolved: Bool = false
        ) -> String {
            let parentValue = parent.map { #""\#($0)""# } ?? "null"
            let resolvedAt = resolved ? #""2026-11-28T08:00:00Z""# : "null"
            let resolvedBy = resolved ? #""member""# : "null"
            let resolvedByID = resolved ? #""u1""# : "null"
            let time = String(format: "2026-11-28T07:%02d:00Z", minute)
            return
                #"{"id":"\#(id)","doc_id":"\#(doc)","parent_id":\#(parentValue),"author_type":"member","author_id":"\#(author)","content":"\#(content)","anchor_quote":"\#(quote)","anchor_prefix":"","anchor_suffix":"","resolved_at":\#(resolvedAt),"resolved_by_type":\#(resolvedBy),"resolved_by_id":\#(resolvedByID),"created_at":"\#(time)","updated_at":"\#(time)"}"#
        }
    }
#endif
