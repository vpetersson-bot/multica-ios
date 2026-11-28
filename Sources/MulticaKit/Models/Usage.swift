import Foundation

/// One token-usage rollup row. The dashboard and runtime endpoints share this
/// shape and differ in which key they group by: `date`, `agent_id`,
/// `squad_id` or `hour`.
public struct UsageRow: Codable, Hashable, Sendable {
    public var date: String?
    public var agentID: String?
    public var squadID: String?
    public var hour: Int?
    public var provider: String
    public var model: String
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheReadTokens: Int
    public var cacheWriteTokens: Int
    /// What the provider charged, in 1e-10 USD.
    public var costUSDTicks: Int?
    /// Tokens the provider did not price; nil on servers older than the cost split.
    public var uncostedInputTokens: Int?
    public var uncostedOutputTokens: Int?
    public var uncostedCacheReadTokens: Int?
    public var uncostedCacheWriteTokens: Int?
    public var taskCount: Int

    public init(
        date: String? = nil, agentID: String? = nil, squadID: String? = nil, hour: Int? = nil, provider: String = "", model: String,
        inputTokens: Int = 0, outputTokens: Int = 0, cacheReadTokens: Int = 0, cacheWriteTokens: Int = 0, costUSDTicks: Int? = nil,
        uncostedInputTokens: Int? = nil, uncostedOutputTokens: Int? = nil, uncostedCacheReadTokens: Int? = nil,
        uncostedCacheWriteTokens: Int? = nil, taskCount: Int = 0
    ) {
        self.date = date
        self.agentID = agentID
        self.squadID = squadID
        self.hour = hour
        self.provider = provider
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.costUSDTicks = costUSDTicks
        self.uncostedInputTokens = uncostedInputTokens
        self.uncostedOutputTokens = uncostedOutputTokens
        self.uncostedCacheReadTokens = uncostedCacheReadTokens
        self.uncostedCacheWriteTokens = uncostedCacheWriteTokens
        self.taskCount = taskCount
    }

    public var totalTokens: Int { inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens }

    /// What the provider charged plus a rate-table estimate for what it
    /// didn't, as the web app computes it (`estimateCost`).
    public var estimatedCost: Double {
        let authoritative = Double(costUSDTicks ?? 0) / 10_000_000_000
        guard let pricing = ModelPricing.resolve(model: model, provider: provider) else { return authoritative }
        let input: Int
        let output: Int
        let cacheRead: Int
        let cacheWrite: Int
        if let uncostedInputTokens {
            (input, output, cacheRead, cacheWrite) = (
                uncostedInputTokens, uncostedOutputTokens ?? 0, uncostedCacheReadTokens ?? 0, uncostedCacheWriteTokens ?? 0
            )
        } else if (costUSDTicks ?? 0) > 0 {
            // Priced without the split: adding an estimate would double-charge it.
            return authoritative
        } else {
            (input, output, cacheRead, cacheWrite) = (inputTokens, outputTokens, cacheReadTokens, cacheWriteTokens)
        }
        let estimate =
            Double(input) * pricing.input + Double(output) * pricing.output + Double(cacheRead) * pricing.cacheRead
            + Double(cacheWrite) * pricing.cacheWrite
        return authoritative + estimate / 1_000_000
    }

    enum CodingKeys: String, CodingKey {
        case date, hour, provider, model
        case agentID = "agent_id"
        case squadID = "squad_id"
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case cacheWriteTokens = "cache_write_tokens"
        case costUSDTicks = "cost_usd_ticks"
        case uncostedInputTokens = "uncosted_input_tokens"
        case uncostedOutputTokens = "uncosted_output_tokens"
        case uncostedCacheReadTokens = "uncosted_cache_read_tokens"
        case uncostedCacheWriteTokens = "uncosted_cache_write_tokens"
        case taskCount = "task_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        agentID = try c.decodeIfPresent(String.self, forKey: .agentID)
        squadID = try c.decodeIfPresent(String.self, forKey: .squadID)
        hour = try c.decodeIfPresent(Int.self, forKey: .hour)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        inputTokens = try c.decodeIfPresent(Int.self, forKey: .inputTokens) ?? 0
        outputTokens = try c.decodeIfPresent(Int.self, forKey: .outputTokens) ?? 0
        cacheReadTokens = try c.decodeIfPresent(Int.self, forKey: .cacheReadTokens) ?? 0
        cacheWriteTokens = try c.decodeIfPresent(Int.self, forKey: .cacheWriteTokens) ?? 0
        costUSDTicks = try c.decodeIfPresent(Int.self, forKey: .costUSDTicks)
        uncostedInputTokens = try c.decodeIfPresent(Int.self, forKey: .uncostedInputTokens)
        uncostedOutputTokens = try c.decodeIfPresent(Int.self, forKey: .uncostedOutputTokens)
        uncostedCacheReadTokens = try c.decodeIfPresent(Int.self, forKey: .uncostedCacheReadTokens)
        uncostedCacheWriteTokens = try c.decodeIfPresent(Int.self, forKey: .uncostedCacheWriteTokens)
        taskCount = try c.decodeIfPresent(Int.self, forKey: .taskCount) ?? 0
    }
}

/// Finished-run time and outcomes, per agent (`agent_id`) or per day (`date`).
public struct RunTimeRow: Codable, Hashable, Sendable {
    public var agentID: String?
    public var date: String?
    public var totalSeconds: Double
    public var taskCount: Int
    public var failedCount: Int
    public var cancelledCount: Int

    public init(
        agentID: String? = nil, date: String? = nil, totalSeconds: Double, taskCount: Int, failedCount: Int = 0, cancelledCount: Int = 0
    ) {
        self.agentID = agentID
        self.date = date
        self.totalSeconds = totalSeconds
        self.taskCount = taskCount
        self.failedCount = failedCount
        self.cancelledCount = cancelledCount
    }

    public var succeededCount: Int { max(0, taskCount - failedCount - cancelledCount) }

    enum CodingKeys: String, CodingKey {
        case date
        case agentID = "agent_id"
        case totalSeconds = "total_seconds"
        case taskCount = "task_count"
        case failedCount = "failed_count"
        case cancelledCount = "cancelled_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agentID = try c.decodeIfPresent(String.self, forKey: .agentID)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        totalSeconds = try c.decodeIfPresent(Double.self, forKey: .totalSeconds) ?? 0
        taskCount = try c.decodeIfPresent(Int.self, forKey: .taskCount) ?? 0
        failedCount = try c.decodeIfPresent(Int.self, forKey: .failedCount) ?? 0
        cancelledCount = try c.decodeIfPresent(Int.self, forKey: .cancelledCount) ?? 0
    }
}

/// Finished runs by outcome. An empty `failureReason` is the succeeded bucket.
public struct FailureRow: Codable, Hashable, Sendable {
    public var agentID: String?
    public var date: String?
    public var failureReason: String
    public var taskCount: Int

    public init(agentID: String? = nil, date: String? = nil, failureReason: String, taskCount: Int) {
        self.agentID = agentID
        self.date = date
        self.failureReason = failureReason
        self.taskCount = taskCount
    }

    enum CodingKeys: String, CodingKey {
        case date
        case agentID = "agent_id"
        case failureReason = "failure_reason"
        case taskCount = "task_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agentID = try c.decodeIfPresent(String.self, forKey: .agentID)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        failureReason = try c.decodeIfPresent(String.self, forKey: .failureReason) ?? ""
        taskCount = try c.decodeIfPresent(Int.self, forKey: .taskCount) ?? 0
    }
}

// MARK: - Pricing

/// USD per million tokens.
public struct ModelPricing: Hashable, Sendable {
    public var input: Double
    public var output: Double
    public var cacheRead: Double
    public var cacheWrite: Double

    public init(input: Double, output: Double, cacheRead: Double, cacheWrite: Double) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
    }

    /// Looks a model up the way the web app does: provider-qualified keys
    /// first, then the bare model id and its canonical spellings.
    public static func resolve(model: String, provider: String = "") -> ModelPricing? {
        guard !model.isEmpty else { return nil }
        let base = candidates(for: model)
        let normalized = provider.trimmingCharacters(in: .whitespaces).lowercased()
        let keys =
            normalized.isEmpty
            ? base : base.map { $0.hasPrefix("\(normalized)/") ? $0 : "\(normalized)/\($0)" } + base
        for key in keys {
            if let hit = table[key] { return hit }
        }
        return nil
    }

    /// The raw id, then routing prefixes stripped, Anthropic dots as dashes,
    /// context tags, Bedrock prefixes and snapshot dates removed.
    static func candidates(for model: String) -> [String] {
        var seen: Set<String> = []
        var out: [String] = []
        func push(_ value: String) {
            guard !value.isEmpty, seen.insert(value).inserted else { return }
            out.append(value)
        }
        let noProvider = stripRoutingPrefix(model)
        let dashed = anthropicDashes(noProvider)
        let noTag = stripContextTag(dashed)
        let bedrock = anthropicDashes(stripContextTag(stripBedrock(noProvider)))
        for value in [model, noProvider, dashed, noTag, bedrock] { push(value) }
        for value in [model, noProvider, dashed, noTag, bedrock] { push(stripDate(value)) }
        return out
    }

    static func stripRoutingPrefix(_ value: String) -> String {
        var out = Substring(value)
        while let separator = out.firstIndex(where: { $0 == "/" || $0 == ":" }), separator != out.startIndex {
            let head = out[..<separator]
            guard let first = head.first, first.isLetter,
                head.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
            else { break }
            out = out[out.index(after: separator)...]
        }
        return String(out)
    }

    static func anthropicDashes(_ value: String) -> String {
        value.hasPrefix("claude-") ? value.replacingOccurrences(of: ".", with: "-") : value
    }

    static func stripContextTag(_ value: String) -> String {
        guard value.hasSuffix("]"), let open = value.lastIndex(of: "[") else { return value }
        return String(value[..<open])
    }

    static func stripBedrock(_ value: String) -> String {
        var rest = Substring(value)
        for region in ["us.", "eu.", "apac.", "global."] where rest.hasPrefix(region) {
            rest = rest.dropFirst(region.count)
            break
        }
        guard rest.hasPrefix("anthropic.claude-") else { return value }
        var result = String(rest.dropFirst("anthropic.".count))
        var tag = ""
        if result.hasSuffix("]"), let open = result.lastIndex(of: "[") {
            tag = String(result[open...])
            result = String(result[..<open])
        }
        if let range = result.range(of: #"-v\d+:\d+$"#, options: .regularExpression) { result.removeSubrange(range) }
        return result + tag
    }

    static func stripDate(_ value: String) -> String {
        guard let range = value.range(of: #"-(20\d{2}-\d{2}-\d{2}|20\d{6}|latest)$"#, options: .regularExpression) else { return value }
        return String(value[..<range.lowerBound])
    }
}
