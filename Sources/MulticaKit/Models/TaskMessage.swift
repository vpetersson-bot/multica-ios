import Foundation

public struct TaskMessageType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let text: TaskMessageType = "text"
    public static let thinking: TaskMessageType = "thinking"
    public static let toolUse: TaskMessageType = "tool_use"
    public static let toolResult: TaskMessageType = "tool_result"
    public static let error: TaskMessageType = "error"
}

/// One row of a run transcript, from `GET /api/tasks/{id}/messages` or a
/// `task:message` realtime event. `seq` orders rows within a run.
public struct TaskMessage: Codable, Hashable, Sendable {
    public var taskID: String
    public var issueID: String
    public var chatSessionID: String?
    public var seq: Int
    public var type: TaskMessageType
    /// Pairs a `tool_use` with its `tool_result` within one execution.
    public var callID: String?
    public var tool: String?
    public var content: String?
    public var input: [String: JSONValue]?
    public var output: String?
    /// `true`: the daemon dropped the rest of the output at the source. `nil`: unknown.
    public var outputTruncated: Bool?
    public var createdAt: Date?
    /// The server withheld this call's input and output from this reader.
    public var detailsHidden: Bool

    public init(
        taskID: String, seq: Int, type: TaskMessageType, issueID: String = "", chatSessionID: String? = nil,
        callID: String? = nil, tool: String? = nil, content: String? = nil, input: [String: JSONValue]? = nil,
        output: String? = nil, outputTruncated: Bool? = nil, createdAt: Date? = nil, detailsHidden: Bool = false
    ) {
        self.taskID = taskID
        self.issueID = issueID
        self.chatSessionID = chatSessionID
        self.seq = seq
        self.type = type
        self.callID = callID
        self.tool = tool
        self.content = content
        self.input = input
        self.output = output
        self.outputTruncated = outputTruncated
        self.createdAt = createdAt
        self.detailsHidden = detailsHidden
    }

    enum CodingKeys: String, CodingKey {
        case seq, type, tool, content, input, output
        case taskID = "task_id"
        case issueID = "issue_id"
        case chatSessionID = "chat_session_id"
        case callID = "call_id"
        case outputTruncated = "output_truncated"
        case createdAt = "created_at"
        case detailsHidden = "details_hidden"
    }

    /// Every field degrades on its own, so one malformed row never empties a transcript.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taskID = (try? c.decodeIfPresent(String.self, forKey: .taskID)) ?? ""
        issueID = (try? c.decodeIfPresent(String.self, forKey: .issueID)) ?? ""
        chatSessionID = try? c.decodeIfPresent(String.self, forKey: .chatSessionID)
        seq = (try? c.decodeIfPresent(Int.self, forKey: .seq)) ?? 0
        type = (try? c.decodeIfPresent(TaskMessageType.self, forKey: .type)) ?? .text
        callID = try? c.decodeIfPresent(String.self, forKey: .callID)
        tool = try? c.decodeIfPresent(String.self, forKey: .tool)
        content = try? c.decodeIfPresent(String.self, forKey: .content)
        input = try? c.decodeIfPresent([String: JSONValue].self, forKey: .input)
        output = try? c.decodeIfPresent(String.self, forKey: .output)
        outputTruncated = try? c.decodeIfPresent(Bool.self, forKey: .outputTruncated)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        detailsHidden = (try? c.decodeIfPresent(Bool.self, forKey: .detailsHidden)) ?? false
    }
}

/// A transcript as the reader sees it: streamed text fragments merged, and
/// each tool call folded together with its result.
public enum TranscriptStep: Hashable, Sendable, Identifiable {
    case text(seq: Int, content: String)
    case thinking(seq: Int, content: String)
    case error(seq: Int, content: String)
    /// Either side can be missing: a running call has no result yet, and a
    /// reconnected stream can deliver a result whose call was never seen.
    case toolCall(seq: Int, tool: String, call: TaskMessage?, result: TaskMessage?)

    public var id: Int { seq }

    public var seq: Int {
        switch self {
        case .text(let seq, _), .thinking(let seq, _), .error(let seq, _), .toolCall(let seq, _, _, _): seq
        }
    }

    /// Merges rows by `seq`. A row the server first sent with its details
    /// hidden is replaced if a fuller copy arrives, as on web.
    public static func merge(_ existing: [TaskMessage], with incoming: [TaskMessage]) -> [TaskMessage] {
        var bySeq = Dictionary(existing.map { ($0.seq, $0) }, uniquingKeysWith: { first, _ in first })
        for message in incoming {
            if let known = bySeq[message.seq], !(known.detailsHidden && !message.detailsHidden) { continue }
            bySeq[message.seq] = message
        }
        return bySeq.values.sorted { $0.seq < $1.seq }
    }

    /// Builds the steps of a transcript from its rows, in `seq` order.
    ///
    /// Adjacent text or thinking fragments split only by daemon flush timing
    /// become one step. Tool results pair with their call by `call_id`; rows
    /// without one fall back to first-in-first-out by tool name.
    public static func build(_ messages: [TaskMessage]) -> [TranscriptStep] {
        var steps: [TranscriptStep] = []
        var callIndexByID: [String: Int] = [:]
        var openCallsByTool: [String: [Int]] = [:]

        for message in messages.sorted(by: { $0.seq < $1.seq }) {
            switch message.type {
            case .text, .thinking:
                let content = message.content ?? ""
                let isThinking = message.type == .thinking
                if let last = steps.last {
                    switch (last, isThinking) {
                    case (.text(let seq, let previous), false):
                        steps[steps.count - 1] = .text(seq: seq, content: previous + content)
                        continue
                    case (.thinking(let seq, let previous), true):
                        steps[steps.count - 1] = .thinking(seq: seq, content: previous + content)
                        continue
                    default: break
                    }
                }
                steps.append(isThinking ? .thinking(seq: message.seq, content: content) : .text(seq: message.seq, content: content))
            case .error:
                steps.append(.error(seq: message.seq, content: message.content ?? message.output ?? ""))
            case .toolUse:
                let tool = message.tool ?? ""
                steps.append(.toolCall(seq: message.seq, tool: tool, call: message, result: nil))
                if let callID = message.callID {
                    callIndexByID[callID] = steps.count - 1
                } else {
                    openCallsByTool[tool, default: []].append(steps.count - 1)
                }
            case .toolResult:
                let tool = message.tool ?? ""
                var index: Int?
                if let callID = message.callID {
                    index = callIndexByID.removeValue(forKey: callID)
                } else if var open = openCallsByTool[tool], !open.isEmpty {
                    index = open.removeFirst()
                    openCallsByTool[tool] = open
                }
                if let index, case .toolCall(let seq, let callTool, let call, .none) = steps[index] {
                    steps[index] = .toolCall(seq: seq, tool: callTool.isEmpty ? tool : callTool, call: call, result: message)
                } else {
                    steps.append(.toolCall(seq: message.seq, tool: tool, call: nil, result: message))
                }
            default:
                // A row type from a newer server: show its text rather than drop it.
                if let content = message.content, !content.isEmpty {
                    steps.append(.text(seq: message.seq, content: content))
                }
            }
        }
        return steps
    }
}

extension TaskMessage {
    /// A one-line summary of a tool call's input: the command, path, pattern
    /// or URL it acted on, whichever the tool sent.
    public var inputSummary: String? {
        guard let input else { return nil }
        for key in ["command", "description", "file_path", "path", "pattern", "query", "url", "prompt"] {
            if let value = input[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? value
            }
        }
        return nil
    }

    /// The full input as pretty-printed JSON, for the expanded row.
    public var inputJSON: String? {
        guard let input, !input.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(input) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
