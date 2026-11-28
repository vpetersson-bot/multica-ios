#if DEBUG
    import Foundation

    /// Demo data for saved-view conditions: a view with advanced (nested
    /// AND/OR) and custom-property conditions, property values on the demo
    /// issues, and a small evaluator for `filters.advanced` and
    /// `filters.properties` so the demo board shows what the server would.
    enum DemoSavedViews {
        /// Shares the Effort (`pr1`, select) and Customer (`pr2`, text)
        /// properties the demo catalog defines.
        static let conditionsView = #"""
            {"id":"v2","workspace_id":"ws-1","owner_id":"u1","name":"Large or Acme","scope_type":"workspace","visibility":"workspace","definition_version":1,"query":{"advancedFilter":{"type":"group","id":"root","match":"any","children":[{"type":"condition","id":"c1","field":"property:pr1","negated":false,"values":["o2"]},{"type":"group","id":"g1","match":"all","children":[{"type":"condition","id":"c2","field":"property:pr2","negated":false,"values":[{"op":"contains","value":"acme"}]},{"type":"condition","id":"c3","field":"priority","negated":false,"values":["urgent","high"]}]}]}},"display":{"viewMode":"list"},"revision":1,"created_at":"2026-11-25T09:00:00Z","updated_at":"2026-11-25T09:00:00Z"}
            """#

        /// Custom-property values on the demo issues, by issue ID.
        static var propertyValues: [String: [String: Any]] {
            [
                "i1": ["pr1": "o1", "pr2": "Acme Bank"],
                "i2": ["pr1": "o2"],
                "i3": ["pr1": "o1", "pr2": "Globex"],
                "i4": ["pr1": "o2", "pr2": "ACME Bank"],
                "i5": ["pr2": "Initech"],
            ]
        }

        /// Whether an issue meets the query's property filters and condition tree.
        static func matches(_ issue: [String: Any], filters: [String: Any]) -> Bool {
            let id = issue["id"] as? String ?? ""
            let values = propertyValues[id] ?? [:]
            if let properties = filters["properties"] as? [String: [Any]] {
                for (property, members) in properties where !members.contains(where: { member(values[property], $0) }) {
                    return false
                }
            }
            if let tree = filters["advanced"] as? [String: Any], let result = evaluate(tree, issue: issue, values: values) {
                return result
            }
            return true
        }

        /// Nil for a node that constrains nothing, which drops out like on the server.
        private static func evaluate(_ node: [String: Any], issue: [String: Any], values: [String: Any]) -> Bool? {
            if let children = node["children"] as? [[String: Any]] {
                let results = children.compactMap { evaluate($0, issue: issue, values: values) }
                guard !results.isEmpty else { return nil }
                return node["match"] as? String == "any" ? results.contains(true) : !results.contains(false)
            }
            guard let field = node["field"] as? String, let members = node["values"] as? [Any], !members.isEmpty else { return nil }
            let matched: Bool
            if field.hasPrefix("property:") {
                let value = values[String(field.dropFirst("property:".count))]
                matched = members.contains { member(value, $0) }
            } else {
                let wanted = members.compactMap { $0 as? String }
                switch field {
                case "statuses": matched = wanted.contains(issue["status"] as? String ?? "")
                case "priorities": matched = wanted.contains(issue["priority"] as? String ?? "")
                case "assignees":
                    let actor = "\(issue["assignee_type"] as? String ?? ""):\(issue["assignee_id"] as? String ?? "")"
                    matched = wanted.contains(actor) || (wanted.contains("none") && issue["assignee_id"] == nil)
                case "label_ids":
                    let labels = (issue["labels"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
                    matched = !Set(wanted).isDisjoint(with: labels)
                default: matched = true
                }
            }
            return node["negate"] as? Bool == true ? !matched : matched
        }

        private static func member(_ value: Any?, _ member: Any) -> Bool {
            if let plain = member as? String {
                if plain == "__none__" { return value == nil }
                return value as? String == plain || (value as? [String])?.contains(plain) == true
            }
            guard let op = member as? [String: Any], let name = op["op"] as? String, let operand = op["value"] as? String else {
                return false
            }
            switch name {
            case "contains": return (value as? String)?.localizedCaseInsensitiveContains(operand) == true
            case "gt", "gte", "lt", "lte":
                guard let number = value as? Double, let bound = Double(operand) else { return false }
                return name == "gt" ? number > bound : name == "gte" ? number >= bound : name == "lt" ? number < bound : number <= bound
            case "before": return (value as? String).map { $0 < operand } ?? false
            case "after": return (value as? String).map { $0 > operand } ?? false
            default: return false
            }
        }
    }
#endif
