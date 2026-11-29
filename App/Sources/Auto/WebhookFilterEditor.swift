import MulticaKit
import SwiftUI

/// The event filter rules of a webhook trigger, as Form sections: each rule
/// is an event, optional actions and payload conditions that must all hold.
/// No rules accepts every event. What the fields hold is what Save sends;
/// an incomplete rule blocks the save and is marked once one was tried.
struct WebhookFilterEditor: View {
    @Binding var rules: [WebhookEventFilterDraft]
    let showErrors: Bool
    /// Older servers drop conditions silently, so new ones need the server's say-so.
    let conditionsSupported: Bool

    var body: some View {
        ForEach($rules) { $rule in
            Section {
                TextField("Event", text: $rule.event, prompt: Text(verbatim: "pull_request"))
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Event")
                if showErrors, rule.eventError != nil {
                    FieldError(text: String(localized: "Enter an event name."))
                }
                TextField("Actions (optional)", text: $rule.actions, prompt: Text("Actions, e.g. opened, closed"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Actions")
                ForEach($rule.conditions) { $condition in
                    NavigationLink {
                        ConditionEditor(condition: $condition, showErrors: showErrors)
                    } label: {
                        ConditionSummary(condition: condition, showErrors: showErrors)
                    }
                }
                .onDelete { offsets in rule.conditions.remove(atOffsets: offsets) }
                if conditionsSupported, rule.conditions.count < WebhookConditionLimits.conditionsPerRule {
                    Button("Add Condition", systemImage: "plus") {
                        rule.conditions.append(WebhookConditionDraft())
                    }
                }
                Button("Remove Rule", systemImage: "trash", role: .destructive) {
                    let id = rule.id
                    rules.removeAll { $0.id == id }
                }
            } header: {
                Text(rule.event.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "New Rule") : rule.event)
                    .textCase(nil)
            } footer: {
                if !rule.conditions.isEmpty {
                    Text("Runs only when the payload matches every condition. Swipe a condition to delete it.")
                }
            }
        }
        Section {
            Button("Add Rule", systemImage: "line.3.horizontal.decrease.circle") {
                rules.append(WebhookEventFilterDraft())
            }
        } header: {
            Text("Event Filters")
        } footer: {
            if rules.isEmpty {
                Text("Every event starts a run. Add a rule to run only for some events, such as pull_request opened.")
            } else {
                Text("A run starts for events that match any rule. Leave actions empty to match every action.")
            }
        }
    }
}

private struct FieldError: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle")
            .font(.caption)
            .foregroundStyle(.red)
    }
}

/// `pull_request.base.ref is one of main, release` on one row.
private struct ConditionSummary: View {
    let condition: WebhookConditionDraft
    let showErrors: Bool

    private var isIncomplete: Bool { condition.pathError != nil || condition.valueError != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(condition.path.isEmpty ? String(localized: "Payload field") : condition.path)
                .font(.callout.monospaced())
                .foregroundStyle(condition.path.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 4) {
                Text(condition.op.title)
                if condition.op != .exists, !condition.value.isEmpty {
                    Text(condition.value).font(.caption.monospaced())
                }
                if condition.ignoreCase, condition.op != .exists {
                    Text("(ignore case)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            if showErrors, isIncomplete {
                FieldError(text: String(localized: "Finish this condition."))
            }
        }
    }
}

/// One payload condition: a dotted field path, an operator, the value and
/// whether case matters.
private struct ConditionEditor: View {
    @Binding var condition: WebhookConditionDraft
    let showErrors: Bool

    var body: some View {
        Form {
            Section {
                TextField("Payload field", text: $condition.path, prompt: Text(verbatim: "pull_request.base.ref"))
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if showErrors || !condition.path.isEmpty, let error = condition.pathError {
                    FieldError(text: error.message)
                }
            } header: {
                Text("Payload Field")
            } footer: {
                Text("Separate field names with dots. Numbers pick a list item and * matches any item, as in labels.*.name.")
            }
            Section {
                Picker("Operator", selection: $condition.op) {
                    ForEach(WebhookConditionOperator.allCases, id: \.self) { op in
                        Text(op.title).tag(op)
                    }
                }
                if condition.op != .exists {
                    TextField(
                        "Value", text: $condition.value,
                        prompt: Text(verbatim: condition.op == .isOneOf ? "main, release" : "main")
                    )
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    if showErrors, let error = condition.valueError {
                        FieldError(text: error.message)
                    }
                    Toggle("Ignore Case", isOn: $condition.ignoreCase)
                }
            } footer: {
                if condition.op == .isOneOf {
                    Text("Separate values with commas. Quote a value that holds a comma.")
                } else if condition.op != .exists {
                    Text("true, false and numbers match those types. Quote them to match text, as in \"42\".")
                }
            }
        }
        .navigationTitle("Condition")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension WebhookFilterFieldError {
    var message: String {
        switch self {
        case .eventRequired: String(localized: "Enter an event name.")
        case .pathRequired: String(localized: "Enter a payload field.")
        case .pathInvalid:
            String(localized: "Separate field names with dots, up to \(WebhookConditionLimits.pathLength) characters.")
        case .valueRequired: String(localized: "Enter a value.")
        case .tooManyValues: String(localized: "Up to \(WebhookConditionLimits.values) values.")
        }
    }
}

extension WebhookConditionOperator {
    var title: String {
        switch self {
        case .equals: String(localized: "is")
        case .notEquals: String(localized: "is not")
        case .contains: String(localized: "contains")
        case .isOneOf: String(localized: "is one of")
        case .exists: String(localized: "exists")
        default: rawValue.replacingOccurrences(of: "_", with: " ")
        }
    }
}
