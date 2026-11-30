import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension JSONValue {
    var arrayCount: Int? {
        if case .array(let values) = self { return values.count }
        return nil
    }
}

private func decodeJSON(_ text: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
}

private func encodeQuery(_ query: IssueTableQuery) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(query))
}

enum ConditionFixtures {
    static let estimate = "11111111-1111-4111-8111-111111111111"
    static let platform = "22222222-2222-4222-8222-222222222222"
    static let archived = "33333333-3333-4333-8333-333333333333"

    /// An advanced filter as the web saves it: nested groups, property
    /// operators, and some members this client must drop.
    static let webTree = #"""
        {"type":"group","id":"root","match":"any","children":[
          {"type":"condition","id":"c1","field":"status","negated":false,"values":["todo","in_review","todo",""]},
          {"type":"group","id":"g1","match":"all","children":[
            {"type":"condition","id":"c2","field":"property:\#(estimate)","negated":false,"values":[{"op":"gte","value":"3"},"__none__",{"op":"between","value":"1"},7]},
            {"type":"condition","id":"c3","field":"assignee","negated":true,"values":["member:u1","none","robot:x","agent:"]},
            {"type":"condition","id":"c4","field":"priority","values":["urgent","bogus"]},
            {"type":"group","id":"too-deep","match":"all","children":[]}
          ]},
          {"type":"condition","field":"dueDate","negated":false,"values":["overdue","someday"]},
          {"type":"condition","id":"c6","field":"creator","values":["none","squad:s1"]},
          {"type":"condition","id":"c7","field":"nonsense","values":["x"]},
          {"type":"condition","id":"c8","field":"property:","values":["x"]},
          {"type":"thing"}
        ]}
        """#
}

@Suite("Saved views: condition trees")
struct FilterTreeTests {
    @Test func sanitizesTheWebTreeLikeTheWeb() throws {
        let tree = try #require(FilterGroup(json: decodeJSON(ConditionFixtures.webTree)))
        #expect(tree.id == "root")
        #expect(tree.match == .any)
        #expect(tree.children.count == 4)

        guard case .condition(let status) = tree.children[0] else { Issue.record("expected a condition"); return }
        #expect(status.values == [.value("todo"), .value("in_review")])

        guard case .group(let group) = tree.children[1] else { Issue.record("expected a group"); return }
        // A group nested under a group is dropped: the server nests one level only.
        #expect(group.children.map(\.id) == ["c2", "c3", "c4"])
        let estimate = try #require(group.condition(id: "c2"))
        #expect(estimate.field == .property(ConditionFixtures.estimate))
        #expect(estimate.values == [.op(.gte, "3"), .value("__none__")])
        let assignee = try #require(group.condition(id: "c3"))
        #expect(assignee.negated)
        #expect(assignee.values == [.value("member:u1"), .value("none")])
        #expect(group.condition(id: "c4")?.values == [.value("urgent")])

        guard case .condition(let due) = tree.children[2] else { Issue.record("expected a condition"); return }
        #expect(!due.id.isEmpty)
        #expect(due.values == [.value("overdue")])
        // "No creator" isn't a thing; only assignee takes `none`.
        #expect(tree.condition(id: "c6")?.values == [.value("squad:s1")])

        #expect(FilterGroup(json: .object(["type": "condition", "field": "status"])) == nil)
        #expect(FilterGroup(json: .object(["match": "any"])) == nil)
        #expect(FilterGroup(json: .null) == nil)
    }

    @Test func savedFormRoundTrips() throws {
        let tree = try #require(FilterGroup(json: decodeJSON(ConditionFixtures.webTree)))
        let reread = try #require(FilterGroup(json: tree.json))
        #expect(reread == tree)
        let encoded = try JSONEncoder().encode(tree.json)
        #expect(try FilterGroup(json: JSONDecoder().decode(JSONValue.self, from: encoded)) == tree)
        #expect(tree.json["children"]?.arrayCount == 4)
        #expect(tree.json["type"] == "group")
    }

    @Test func tableFormUsesServerFieldNamesAndDropsEmptyRows() throws {
        var tree = FilterGroup(id: "r", match: .all)
        tree.children = [
            .condition(FilterCondition(field: .dimension(.label), negated: true, values: [.value("l1")])),
            .condition(FilterCondition(field: .dimension(.projectStatus), values: [.value("paused")])),
            .condition(FilterCondition(field: .dimension(.status))),
            .group(FilterGroup(match: .any, children: [.condition(FilterCondition(field: .dimension(.priority)))])),
            .group(
                FilterGroup(
                    match: .any,
                    children: [
                        .condition(FilterCondition(field: .property("p"), values: [.op(.contains, "ios"), .value("__none__")])),
                        .condition(FilterCondition(field: .dimension(.dueDate), values: [.value("today")])),
                    ])),
        ]
        let json = try #require(tree.tableJSON)
        let expected = try decodeJSON(
            #"""
            {"match":"all","children":[
              {"field":"label_ids","negate":true,"values":["l1"]},
              {"field":"project_statuses","values":["paused"]},
              {"match":"any","children":[
                {"field":"property:p","values":[{"op":"contains","value":"ios"},"__none__"]},
                {"field":"due_dates","values":["today"]}]}]}
            """#)
        #expect(json == expected)
        #expect(FilterGroup(children: [.condition(FilterCondition(field: .dimension(.status)))]).tableJSON == nil)
        #expect(tree.activeConditionCount == 4)
        #expect(tree.conditionSlots == 6)
        #expect(tree.uses(.dimension(.dueDate)))
        #expect(!tree.uses(.dimension(.status)))
    }

    @Test func editingAddsRemovesAndRegroups() throws {
        var tree = FilterGroup()
        let addedStatus = tree.addCondition(.dimension(.status))
        let status = try #require(addedStatus)
        let addedGroup = tree.addGroup(.dimension(.priority))
        let group = try #require(addedGroup)
        let addedInner = tree.addCondition(.property("p"), to: group.id)
        let inner = try #require(addedInner)
        #expect(tree.conditions.map(\.field) == [.dimension(.status), .dimension(.priority), .property("p")])
        #expect(tree.node(id: group.id) != nil)

        var edited = status
        edited.values = [.value("todo")]
        edited.negated = true
        tree.update(edited)
        #expect(tree.condition(id: status.id) == edited)

        tree.setMatch(.any, group: tree.id)
        tree.setMatch(.all, group: group.id)
        #expect(tree.match == .any)
        guard case .group(let updatedGroup)? = tree.node(id: group.id) else { Issue.record("group missing"); return }
        #expect(updatedGroup.match == .all)

        tree.remove(id: inner.id)
        #expect(tree.condition(id: inner.id) == nil)
        tree.remove(id: group.id)
        #expect(tree.children.map(\.id) == [status.id])
        // A condition can't go into a group that doesn't exist.
        let missing = tree.addCondition(.dimension(.label), to: "missing")
        #expect(missing == nil)
    }

    @Test func duplicatingAndGroupingConditions() throws {
        var tree = FilterGroup(match: .all)
        let added0 = tree.addCondition(.dimension(.status))
        let first = try #require(added0)
        var valued = first
        valued.values = [.value("todo")]
        tree.update(valued)
        let copied = tree.duplicate(id: first.id)
        let copy = try #require(copied)
        #expect(copy.id != first.id)
        #expect(tree.children.map(\.id) == [first.id, copy.id])
        #expect(tree.condition(id: copy.id)?.values == [.value("todo")])

        let wrapped = tree.turnIntoGroup(id: copy.id)
        let group = try #require(wrapped)
        // The new group takes the other word.
        #expect(group.match == .any)
        #expect(!tree.isTopLevel(copy.id))
        #expect(tree.isTopLevel(group.id))
        // A condition already in a group can't be turned into another one.
        let nested = tree.turnIntoGroup(id: copy.id)
        #expect(nested == nil)
        // Duplicates inside a group stay in that group.
        let inner = tree.duplicate(id: copy.id)
        #expect(inner != nil)
        guard case .group(let updated)? = tree.node(id: group.id) else { Issue.record("group missing"); return }
        #expect(updated.children.count == 2)
        let added = tree.addGroup(.dimension(.label))
        #expect(added?.match == .any)
    }

    @Test func conditionLimitMatchesTheServer() {
        var tree = FilterGroup()
        for _ in 0..<FilterTree.maxConditions { tree.addCondition(.dimension(.status)) }
        #expect(!tree.canAddCondition)
        let condition = tree.addCondition(.dimension(.label))
        let group = tree.addGroup(.dimension(.label))
        #expect(condition == nil)
        #expect(group == nil)
        #expect(tree.conditionSlots == 50)
    }

    @Test func removingConditionsPrunesWhatIsLeft() {
        let tree = FilterGroup(
            match: .any,
            children: [
                .condition(FilterCondition(field: .dimension(.project), values: [.value("p1")])),
                .group(
                    FilterGroup(children: [.condition(FilterCondition(field: .property("gone"), values: [.value("x")]))])),
            ])
        let stripped = tree.removingConditions { $0.field == .property("gone") }
        #expect(stripped?.children.count == 1)
        #expect(tree.removingConditions { _ in true } == nil)
    }

    @Test func canonicalFormIgnoresIdsAndValueOrder() {
        let a = FilterGroup(
            id: "a", children: [.condition(FilterCondition(id: "x", field: .dimension(.status), values: [.value("todo"), .value("done")]))])
        let b = FilterGroup(
            id: "b",
            children: [
                .condition(FilterCondition(id: "y", field: .dimension(.status), values: [.value("done"), .value("todo")])),
                .condition(FilterCondition(field: .dimension(.label))),
            ])
        #expect(a != b)
        #expect(a.canonical == b.canonical)
        #expect(FilterGroup().canonical == nil)
    }

    @Test func foldsFlatPropertyFiltersIntoATree() throws {
        let filters: [String: [FilterValue]] = ["b": [.value("x")], "a": [.op(.lt, "5")], "empty": []]
        let all = FilterGroup(
            id: "r", match: .all, children: [.condition(FilterCondition(field: .dimension(.status), values: [.value("todo")]))])
        let folded = try #require(all.folding(propertyFilters: filters))
        #expect(folded.conditions.map(\.field) == [.dimension(.status), .property("a"), .property("b")])

        let any = FilterGroup(
            id: "r", match: .any,
            children: [
                .condition(FilterCondition(field: .dimension(.status), values: [.value("todo")])),
                .condition(FilterCondition(field: .dimension(.label), values: [.value("l1")])),
            ])
        let wrapped = try #require(any.folding(propertyFilters: filters))
        #expect(wrapped.id == "r")
        #expect(wrapped.match == .all)
        guard case .group(let inner) = wrapped.children[0] else { Issue.record("expected the old root as a group"); return }
        #expect(inner.match == .any)
        #expect(inner.children == any.children)
        #expect(wrapped.children.count == 3)

        var nested = any
        nested.children.append(.group(FilterGroup()))
        #expect(nested.folding(propertyFilters: filters) == nil)
        #expect(nested.folding(propertyFilters: [:]) == nested)
    }
}

@Suite("Saved views: condition operators")
struct FilterOperatorTests {
    let text = FilterField.property("t").spec(propertyType: .text)
    let number = FilterField.property("n").spec(propertyType: .number)
    let date = FilterField.property("d").spec(propertyType: .date)
    let select = FilterField.property("s").spec(propertyType: .select)

    @Test func specsMatchTheWebPerFieldAndType() {
        #expect(FilterField.dimension(.status).spec().operators == [.is, .isNot])
        #expect(FilterField.dimension(.assignee).spec().operators == [.is, .isNot, .isEmpty, .isNotEmpty])
        #expect(FilterField.dimension(.label).spec().kind == .multi)
        #expect(text.operators == [.is, .isNot, .contains, .notContains, .isEmpty, .isNotEmpty])
        #expect(number.operators == [.is, .isNot, .gt, .gte, .lt, .lte, .isEmpty, .isNotEmpty])
        #expect(date.operators == [.is, .isNot, .before, .after, .isEmpty, .isNotEmpty])
        #expect(select.kind == .option)
        #expect(FilterField.property("m").spec(propertyType: .multiActor).kind == .multi)
        #expect(FilterField.property("l").spec(propertyType: .multiURL).kind == .list)
        #expect(FilterField.property("u").spec(propertyType: .url).kind == .text)
        #expect(FilterField.property("x").spec(propertyType: "future").kind == .option)
        #expect(FilterField.property("x").spec().kind == .option)
        #expect(IssuePropertyType.number.simpleOperators == [.gt, .gte, .lt, .lte])
        #expect(IssuePropertyType.checkbox.isFilterable)
        #expect(!IssuePropertyType(rawValue: "future").isFilterable)
    }

    @Test func storedConditionsReadAsOperators() {
        func condition(_ values: [FilterValue], negated: Bool = false, field: FilterField = .property("t")) -> FilterCondition {
            FilterCondition(field: field, negated: negated, values: values)
        }
        #expect(condition([.value("a")]).filterOperator(text) == .is)
        #expect(condition([.value("a")], negated: true).filterOperator(text) == .isNot)
        #expect(condition([.op(.contains, "a")]).filterOperator(text) == .contains)
        #expect(condition([.op(.contains, "a")], negated: true).filterOperator(text) == .notContains)
        #expect(condition([.op(.lte, "4")]).filterOperator(number) == .lte)
        #expect(condition([.value("__none__")]).filterOperator(text) == .isEmpty)
        #expect(condition([.value("__none__")], negated: true).filterOperator(text) == .isNotEmpty)
        #expect(
            condition([.value("none")], field: .dimension(.assignee)).filterOperator(FilterField.dimension(.assignee).spec()) == .isEmpty)
        // A non-nullable field never reads as empty.
        #expect(condition([.value("none")], field: .dimension(.status)).filterOperator(FilterField.dimension(.status).spec()) == .is)
        #expect(condition([.op(.after, "2026-01-01"), .value("__none__")]).text == "2026-01-01")
        #expect(condition([.value("__none__"), .value("x")]).text == "x")
    }

    @Test func typedValuesKeepNoValueAlongside() {
        let base = FilterCondition(field: .property("t"), values: [.value("__none__")])
        let typed = base.withText(.contains, "  ios ")
        #expect(typed.values == [.op(.contains, "ios"), .value("__none__")])
        #expect(!typed.negated)
        let negated = typed.withText(.notContains, "ios")
        #expect(negated.negated)
        #expect(negated.values == [.op(.contains, "ios"), .value("__none__")])
        #expect(typed.withText(.is, "").values == [.value("__none__")])
        #expect(typed.withText(.is, "__none__").values == [.value("__none__")])
        #expect(typed.withText(.isEmpty, "ios").values.isEmpty)
    }

    @Test func operandsAreCheckedLikeTheServerChecksThem() {
        func valid(_ value: FilterValue) -> Bool { FilterCondition(field: .property("p"), values: [value]).hasValidOperands }
        #expect(valid(.op(.gt, "3.5")))
        #expect(valid(.op(.lte, "-2")))
        #expect(!valid(.op(.gt, "abc")))
        #expect(!valid(.op(.gt, "inf")))
        #expect(valid(.op(.before, "2026-02-28")))
        #expect(!valid(.op(.after, "2026-02-30")))
        #expect(!valid(.op(.after, "2026-2-3")))
        #expect(!valid(.op(.contains, "")))
        #expect(valid(.value("anything")))
    }

    @Test func switchingOperatorsKeepsWhatStillMeansSomething() {
        let typed = FilterCondition(field: .property("n"), values: [.value("3")])
        #expect(typed.withOperator(.gt, spec: number).values == [.op(.gt, "3")])
        #expect(typed.withOperator(.isNot, spec: number).negated)
        let empty = typed.withOperator(.isNotEmpty, spec: number)
        #expect(empty.values == [.value("__none__")])
        #expect(empty.negated)
        // Back from emptiness, there's no value to carry.
        #expect(empty.withOperator(.lt, spec: number).values.isEmpty)

        let picked = FilterCondition(field: .property("s"), values: [.value("o1"), .value("o2")])
        let not = picked.withOperator(.isNot, spec: select)
        #expect(not.negated)
        #expect(not.values == picked.values)
        #expect(picked.withOperator(.isEmpty, spec: select).withOperator(.is, spec: select).values.isEmpty)
        #expect(picked.withField(.dimension(.status)).values.isEmpty)
        #expect(picked.withField(.dimension(.status)).id == picked.id)
    }
}

@Suite("Saved views: simple and advanced filters")
struct AdvancedModeTests {
    @Test func enteringAdvancedMovesTheSimpleSelectionIntoATree() throws {
        var filters = IssueFilters()
        filters.statuses = [.todo]
        filters.assignees = [ActorFilter(type: .agent, id: "ag1")]
        filters.includeNoAssignee = true
        filters.projectStatuses = [.paused]
        filters.negated = [.assignee, .label]
        filters.propertyFilters = ["p": [.op(.gt, "2")]]
        filters.agentRunning = true
        filters.enterAdvanced()

        let tree = try #require(filters.advanced)
        #expect(tree.match == .all)
        #expect(
            tree.conditions.map(\.field) == [.dimension(.status), .dimension(.assignee), .dimension(.projectStatus), .property("p")])
        #expect(tree.conditions[1].negated)
        #expect(tree.conditions[1].values == [.value("agent:ag1"), .value("none")])
        #expect(filters.statuses.isEmpty && filters.assignees.isEmpty && filters.propertyFilters.isEmpty)
        #expect(filters.agentRunning)
        #expect(filters.activeCount == 5)

        #expect(filters.canExitAdvanced)
        filters.exitAdvanced()
        #expect(filters.advanced == nil)
        #expect(filters.statuses == [.todo])
        #expect(filters.includeNoAssignee)
        #expect(filters.negated == [.assignee])
        #expect(filters.propertyFilters == ["p": [.op(.gt, "2")]])
        #expect(filters.agentRunning)
    }

    @Test func treesSimpleFiltersCannotSayStayAdvanced() {
        let todo = FilterNode.condition(FilterCondition(field: .dimension(.status), values: [.value("todo")]))
        let label = FilterNode.condition(FilterCondition(field: .dimension(.label), values: [.value("l1")]))
        #expect(IssueFilters.simple(from: FilterGroup(match: .any, children: [todo, label])) == nil)
        #expect(IssueFilters.simple(from: FilterGroup(match: .any, children: [todo])) != nil)
        #expect(IssueFilters.simple(from: FilterGroup(children: [todo, todo])) == nil)
        #expect(IssueFilters.simple(from: FilterGroup(children: [.group(FilterGroup(children: [todo]))])) == nil)
        let notProperty = FilterNode.condition(FilterCondition(field: .property("p"), negated: true, values: [.value("x")]))
        #expect(IssueFilters.simple(from: FilterGroup(children: [notProperty])) == nil)
        // Empty rows don't count.
        let emptyLabel = FilterNode.condition(FilterCondition(field: .dimension(.label)))
        #expect(IssueFilters.simple(from: FilterGroup(match: .any, children: [todo, emptyLabel]))?.statuses == [.todo])

        var filters = IssueFilters()
        filters.advanced = FilterGroup(match: .any, children: [todo, label])
        #expect(!filters.canExitAdvanced)
        let exited = filters.exitAdvanced()
        #expect(!exited)
        #expect(filters.advanced != nil)
    }

    @Test func enteringAdvancedAgainFoldsNewSimpleFiltersIn() throws {
        var filters = IssueFilters()
        filters.advanced = FilterGroup(
            id: "r", match: .any,
            children: [
                .condition(FilterCondition(field: .dimension(.status), values: [.value("todo")])),
                .condition(FilterCondition(field: .dimension(.label), values: [.value("l1")])),
            ])
        filters.priorities = [.high]
        filters.enterAdvanced()
        let tree = try #require(filters.advanced)
        #expect(tree.match == .all)
        #expect(tree.children.count == 2)
        #expect(filters.priorities.isEmpty)
        #expect(tree.conditions.last?.field == .dimension(.priority))
    }

    @Test func viewQueryRoundTripsConditionsAndProperties() throws {
        var filters = IssueFilters()
        filters.projectStatuses = [.inProgress]
        filters.propertyFilters = [ConditionFixtures.platform: [.value("opt-ios"), .value("__none__")], "empty": []]
        let query = filters.viewQuery()
        #expect(query["projectStatusFilters"] == .array(["in_progress"]))
        #expect(query["propertyFilters"] == .object([ConditionFixtures.platform: .array(["opt-ios", "__none__"])]))
        #expect(query["advancedFilter"] == .null)
        let reread = IssueFilters(viewQuery: query)
        #expect(reread.normalized == filters.normalized)
        #expect(reread.advanced == nil)

        var advanced = IssueFilters()
        advanced.advanced = FilterGroup(json: try decodeJSON(ConditionFixtures.webTree))
        #expect(advanced.advanced != nil)
        let saved = advanced.viewQuery()
        #expect(IssueFilters(viewQuery: saved) == advanced)
        // Encoded and decoded through JSON as the server stores it.
        let stored = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(saved))
        #expect(IssueFilters(viewQuery: stored) == advanced)

        // An empty tree saves as null, like the web's pruned tree.
        var blank = IssueFilters()
        blank.advanced = FilterGroup(children: [.condition(FilterCondition(field: .dimension(.status)))])
        #expect(blank.viewQuery()["advancedFilter"] == .null)
        #expect(blank.isEmpty)
        #expect(blank.normalized == IssueFilters())
    }

    @Test func propertyFiltersDropMembersTheServerWouldReject() throws {
        let query = try JSONDecoder().decode(
            [String: JSONValue].self,
            from: Data(
                #"{"propertyFilters":{"a":["x","",{"op":"lt","value":"4"},{"op":"near","value":"1"},"x",3],"b":[],"c":"oops","":["x"]}}"#
                    .utf8))
        let filters = IssueFilters(viewQuery: query)
        #expect(filters.propertyFilters == ["a": [.value("x"), .op(.lt, "4")]])
        #expect(filters.activeCount == 1)
        #expect(filters.usesProperties)
    }

    @Test func mergingKeepsTheViewTreeAndUnitesProperties() {
        var base = IssueFilters()
        base.propertyFilters = ["p": [.value("a")]]
        var own = IssueFilters()
        own.propertyFilters = ["p": [.value("a"), .value("b")], "q": [.value("c")]]
        own.advanced = FilterGroup(children: [.condition(FilterCondition(field: .dimension(.status), values: [.value("todo")]))])
        let merged = base.merging(own)
        #expect(merged.propertyFilters == ["p": [.value("a"), .value("b")], "q": [.value("c")]])
        #expect(merged.advanced == own.advanced)
    }

    @Test func namedStatusesComeFromPositiveConditions() {
        var filters = IssueFilters()
        filters.statuses = [.cancelled]
        filters.advanced = FilterGroup(
            match: .any,
            children: [
                .condition(FilterCondition(field: .dimension(.status), values: [.value("done")])),
                .condition(FilterCondition(field: .dimension(.status), negated: true, values: [.value("backlog")])),
            ])
        #expect(filters.namedStatuses == [.cancelled, .done])
        filters.negated = [.status]
        #expect(filters.namedStatuses == [.done])
    }
}

@Suite("Saved views: issue-table query with conditions")
struct ConditionQueryTests {
    @Test func sendsTheTreeAndPropertiesTheWayTheWebDoes() throws {
        var filters = IssueFilters()
        filters.projectStatuses = [.paused]
        filters.negated = [.projectStatus]
        filters.propertyFilters = [ConditionFixtures.estimate: [.op(.gte, "3")], ConditionFixtures.archived: [.value("x")]]
        filters.advanced = FilterGroup(
            match: .any,
            children: [
                .condition(FilterCondition(field: .dimension(.status), values: [.value("todo")])),
                .condition(FilterCondition(field: .property(ConditionFixtures.archived), values: [.value("y")])),
                .group(
                    FilterGroup(
                        match: .all,
                        children: [
                            .condition(FilterCondition(field: .dimension(.relation), values: [.value("assigned")])),
                            .condition(FilterCondition(field: .dimension(.label))),
                        ])),
            ])
        let query = IssueTableQuery(
            filters: filters, today: "2026-11-28", activePropertyIDs: [ConditionFixtures.estimate, ConditionFixtures.platform])
        let f = try #require(try encodeQuery(query)["filters"])
        #expect(f["project_statuses"] == .array(["paused"]))
        #expect(f["negate"] == .array(["project_statuses"]))
        #expect(f["properties"] == .object([ConditionFixtures.estimate: .array([.object(["op": "gte", "value": "3"])])]))
        let expected = try decodeJSON(
            #"{"match":"any","children":[{"field":"statuses","values":["todo"]},{"match":"all","children":[{"field":"relations","values":["assigned"]}]}]}"#
        )
        #expect(f["advanced"] == expected)
        // No due-date bucket anywhere, so no day is sent.
        #expect(f["today"] == nil)

        // Before the catalog is known, every property filter goes through unchanged.
        let unknown = try #require(try encodeQuery(IssueTableQuery(filters: filters))["filters"])
        #expect(unknown["properties"]?[ConditionFixtures.archived] == .array(["x"]))
        #expect(unknown["advanced"]?["children"]?.arrayCount == 3)
    }

    @Test func dueDatesInTheTreeSendToday() throws {
        var filters = IssueFilters()
        filters.advanced = FilterGroup(children: [.condition(FilterCondition(field: .dimension(.dueDate), values: [.value("overdue")]))])
        let f = try #require(try encodeQuery(IssueTableQuery(filters: filters, today: "2026-11-28"))["filters"])
        #expect(f["today"] == "2026-11-28")
        #expect(f["advanced"]?["children"] == .array([.object(["field": "due_dates", "values": .array(["overdue"])])]))
    }

    @Test func projectScopeDropsProjectConditions() throws {
        var filters = IssueFilters()
        filters.advanced = FilterGroup(
            children: [
                .condition(FilterCondition(field: .dimension(.project), values: [.value("p2")])),
                .condition(FilterCondition(field: .dimension(.priority), values: [.value("high")])),
            ])
        let f = try #require(try encodeQuery(IssueTableQuery(scope: .project(id: "p1"), filters: filters))["filters"])
        #expect(
            f["advanced"] == .object(["match": "all", "children": .array([.object(["field": "priorities", "values": .array(["high"])])])]))

        var onlyProject = IssueFilters()
        onlyProject.advanced = FilterGroup(children: [.condition(FilterCondition(field: .dimension(.project), values: [.value("p2")]))])
        let g = try #require(try encodeQuery(IssueTableQuery(scope: .project(id: "p1"), filters: onlyProject))["filters"])
        #expect(g["advanced"] == nil)
    }

    @Test func emptyConditionsSendNothing() throws {
        var filters = IssueFilters()
        filters.advanced = FilterGroup(children: [.condition(FilterCondition(field: .dimension(.status)))])
        filters.propertyFilters = ["p": []]
        let f = try #require(try encodeQuery(IssueTableQuery(filters: filters))["filters"])
        #expect(f["advanced"] == nil)
        #expect(f["properties"] == nil)
    }
}

@MainActor
@Suite("Saved views: stores with conditions")
struct ConditionStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    nonisolated static let catalog = #"""
        {"properties":[
         {"id":"\#(ConditionFixtures.estimate)","name":"Estimate","type":"number","config":{},"position":2,"archived":false},
         {"id":"\#(ConditionFixtures.platform)","name":"Platform","type":"select","config":{"options":[{"id":"opt-ios","name":"iOS","color":"#3b82f6"}]},"position":1,"archived":false},
         {"id":"\#(ConditionFixtures.archived)","name":"Old","type":"text","config":{},"position":3,"archived":true}],"total":3}
        """#

    static func handler(groups: String = WorkFixtures.groups) -> HandlerTransport.Handler {
        { request in
            switch request.route {
            case "GET /api/properties": return (200, catalog)
            case "POST /api/issues/table/groups": return (200, groups)
            case "POST /api/issues/table/rows":
                let key = request.jsonBody?["group_key"]?.stringValue ?? ""
                let cursor = request.jsonBody?["page"]?["cursor"]?.stringValue
                if key == "status:todo" {
                    return cursor == nil
                        ? (200, WorkFixtures.rows(["t1", "t2"], status: "todo", total: 3, next: "c2"))
                        : (200, WorkFixtures.rows(["t3"], status: "todo", total: 3))
                }
                return (
                    200, WorkFixtures.rows(key == "status:cancelled" ? ["c1"] : [], status: "x", total: key == "status:cancelled" ? 1 : 0)
                )
            default: return (404, #"{"message":"no route"}"#)
            }
        }
    }

    static func viewWithConditions() throws -> SavedIssueView {
        let json = #"""
            {"id":"v9","workspace_id":"ws-1","owner_id":"u1","name":"Estimated or iOS","scope_type":"workspace","visibility":"workspace",
             "definition_version":1,"query":{"advancedFilter":{"type":"group","id":"r","match":"any","children":[
               {"type":"condition","id":"c1","field":"property:\#(ConditionFixtures.estimate)","negated":false,"values":[{"op":"gte","value":"3"}]},
               {"type":"condition","id":"c2","field":"property:\#(ConditionFixtures.platform)","negated":false,"values":["opt-ios"]},
               {"type":"condition","id":"c3","field":"property:\#(ConditionFixtures.archived)","negated":false,"values":["x"]},
               {"type":"condition","id":"c4","field":"status","negated":false,"values":["cancelled"]}]},
             "unreadFilter":false},"display":{"viewMode":"board"},"revision":2}
            """#
        return try JSONDecoder.multica.decode(SavedIssueView.self, from: Data(json.utf8))
    }

    @Test func savedViewConditionsReachEveryTableRequest() async throws {
        let transport = HandlerTransport(Self.handler())
        let view = try Self.viewWithConditions()
        #expect(view.unsupportedConditions.isEmpty)
        let store = IssueBoardStore(api: APIClient(server: server, transport: transport))
        store.load(view: view)
        #expect(!store.differs(from: view))
        store.pageSize = 2
        await store.refresh()

        // The catalog loads once, first, so the archived property drops out of every request.
        #expect(transport.requests.first?.route == "GET /api/properties")
        #expect(store.properties?.map(\.id) == [ConditionFixtures.platform, ConditionFixtures.estimate])
        #expect(store.property(id: ConditionFixtures.archived) == nil)
        let tables = transport.requests.filter { $0.route.hasPrefix("POST /api/issues/table/") }
        #expect(tables.count == 4)
        for request in tables {
            let advanced = try #require(request.jsonBody?["query"]?["filters"]?["advanced"])
            #expect(advanced["match"] == "any")
            #expect(advanced["children"]?.arrayCount == 3)
            #expect(advanced["children"].map { "\($0)" }?.contains(ConditionFixtures.archived) == false)
        }

        // Counts are the server's; paging continues the same query.
        let todo = try #require(store.state.value?.first)
        #expect(todo.count == 3)
        await store.loadMore(todo)
        #expect(store.state.value?.first?.issues.map(\.id) == ["t1", "t2", "t3"])
        let page = try #require(transport.requests.last)
        #expect(page.jsonBody?["page"]?["cursor"] == "c2")
        #expect(page.jsonBody?["query"]?["filters"]?["advanced"]?["children"]?.arrayCount == 3)
        #expect(transport.requests.filter { $0.route == "GET /api/properties" }.count == 1)

        // The view asks for Cancelled by name, so its column shows though closed statuses are hidden.
        let statuses = IssueStatus.builtInOrder.map(IssueStatusDefinition.builtIn)
        #expect(store.visibleColumns(statuses: statuses).map(\.status) == [.todo, .done, .cancelled])
        #expect(store.totalCount(statuses: statuses) == 4)
    }

    @Test func editingConditionsMarksTheViewChangedAndChangesTheQuery() throws {
        let view = try Self.viewWithConditions()
        let store = IssueBoardStore(api: APIClient(server: server, transport: HandlerTransport(Self.handler())))
        store.load(view: view)
        let before = store.queryKey
        var tree = try #require(store.filters.advanced)
        tree.setMatch(.all, group: tree.id)
        store.filters.advanced = tree
        #expect(store.differs(from: view))
        #expect(store.queryKey != before)
        // An empty row changes nothing.
        store.load(view: view)
        tree = try #require(store.filters.advanced)
        tree.addCondition(.dimension(.label))
        store.filters.advanced = tree
        #expect(!store.differs(from: view))
        #expect(store.queryKey == before)
    }

    @Test func propertyChangesReloadOnlyWhenTheyCanMatter() async throws {
        let transport = HandlerTransport(Self.handler())
        let store = IssueBoardStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        let plain = transport.requests.count
        let event = RealtimeEvent(type: "issue_properties:changed", payloadData: Data("{}".utf8))
        await store.apply(event)
        #expect(transport.requests.count == plain)

        store.filters.propertyFilters = [ConditionFixtures.platform: [.value("opt-ios")]]
        await store.refresh()
        let filtered = transport.requests.count
        await store.apply(event)
        #expect(transport.requests.count > filtered)
        let groups = try #require(transport.requests.last { $0.route == "POST /api/issues/table/groups" })
        #expect(groups.jsonBody?["query"]?["filters"]?["properties"] == .object([ConditionFixtures.platform: .array(["opt-ios"])]))
    }

    @Test func savingAViewWritesConditionsBack() async throws {
        let view = try Self.viewWithConditions()
        let transport = HandlerTransport { request in
            switch request.route {
            case "PATCH /api/issue-views/v9", "POST /api/issue-views":
                let body = request.jsonBody ?? [:]
                let query = body["query"] ?? .object([:])
                let data = (try? JSONEncoder().encode(query)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                return (
                    200,
                    #"{"id":"v9","workspace_id":"ws-1","owner_id":"u1","name":"x","scope_type":"workspace","visibility":"private","definition_version":1,"query":\#(data),"display":{},"revision":3}"#
                )
            default: return (404, "{}")
            }
        }
        let store = SavedViewsStore(api: APIClient(server: server, transport: transport), userID: "u1")
        var filters = view.filters
        var tree = try #require(filters.advanced)
        let addedGroup = tree.addGroup(.dimension(.priority))
        let added = try #require(addedGroup)
        var priority = try #require(tree.condition(id: added.children[0].id))
        priority.values = [.value("urgent")]
        tree.update(priority)
        filters.advanced = tree
        filters.propertyFilters = [:]

        let updated = try await store.update(view, filters: filters)
        let patch = try #require(transport.requests.last?.jsonBody)
        let saved = try #require(patch["query"]?["advancedFilter"])
        #expect(saved["children"]?.arrayCount == 5)
        #expect(saved["id"] == "r")
        #expect(patch["query"]?["unreadFilter"] == .bool(false))
        #expect(updated.filters.normalized == filters.normalized)

        let created = try await store.create(name: "Copy", visibility: .private, filters: filters, display: IssueDisplay())
        #expect(created.filters.advanced?.conditions.count == 5)
        let create = try #require(transport.requests.last?.jsonBody)
        #expect(create["query"]?["advancedFilter"]?["match"] == "any")
    }
}
