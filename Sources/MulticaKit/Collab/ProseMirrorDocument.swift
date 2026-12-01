import Foundation

/// A ProseMirror node read from the shared Yjs document, the way
/// y-prosemirror's `yXmlFragmentToProseMirrorRootNode` builds it.
public struct PMNode: Equatable, Sendable {
    public struct Mark: Equatable, Sendable {
        public var type: String
        public var attributes: [String: JSONValue]
    }

    public var type: String
    public var attributes: [String: JSONValue]
    public var text: String?
    public var marks: [Mark]
    public var content: [PMNode]

    public init(
        type: String, attributes: [String: JSONValue] = [:], text: String? = nil, marks: [Mark] = [], content: [PMNode] = []
    ) {
        self.type = type
        self.attributes = attributes
        self.text = text
        self.marks = marks
        self.content = content
    }

    /// The editor document held in a Yjs fragment (`default` for Tiptap).
    public static func document(from fragment: [YXmlNode]) -> PMNode {
        PMNode(type: "doc", content: nodes(from: fragment))
    }

    private static func nodes(from xml: [YXmlNode]) -> [PMNode] {
        var result: [PMNode] = []
        for node in xml {
            switch node {
            case .element(let name, let attributes, let children):
                result.append(PMNode(type: name, attributes: attributes.filter { $0.value != .null }, content: nodes(from: children)))
            case .text(let runs):
                for run in runs where run.embed == nil && !run.text.isEmpty {
                    let marks = run.attributes.map { key, value in
                        let name = markName(key)
                        var attributes: [String: JSONValue] = [:]
                        if case .object(let object) = value { attributes = object.filter { $0.value != .null } }
                        return Mark(type: name, attributes: attributes)
                    }
                    .sorted { $0.type < $1.type }
                    if var last = result.last, last.type == "text", last.marks == marks {
                        last.text = (last.text ?? "") + run.text
                        result[result.count - 1] = last
                    } else {
                        result.append(PMNode(type: "text", text: run.text, marks: marks))
                    }
                }
            }
        }
        return result
    }

    /// Overlapping marks of one type are stored as `name--<8 char hash>` (`yattr2markname`).
    static func markName(_ key: String) -> String {
        let characters = Array(key)
        guard characters.count > 10, characters[characters.count - 10] == "-", characters[characters.count - 9] == "-" else { return key }
        let hash = characters.suffix(8)
        guard hash.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "+" || $0 == "/" || $0 == "=" }) else { return key }
        return String(characters.dropLast(10))
    }

    /// ProseMirror JSON without null or empty attributes, marks sorted by type.
    public var json: JSONValue {
        var object: [String: JSONValue] = ["type": .string(type)]
        if !attributes.isEmpty { object["attrs"] = .object(attributes) }
        if let text { object["text"] = .string(text) }
        if !marks.isEmpty {
            object["marks"] = .array(
                marks.map { mark in
                    var value: [String: JSONValue] = ["type": .string(mark.type)]
                    if !mark.attributes.isEmpty { value["attrs"] = .object(mark.attributes) }
                    return .object(value)
                })
        }
        if !content.isEmpty { object["content"] = .array(content.map(\.json)) }
        return .object(object)
    }

    func attribute(_ key: String) -> String? {
        switch attributes[key] {
        case .string(let value): value
        case .number(let value): value.rounded() == value ? String(Int(value)) : String(value)
        case .bool(let value): String(value)
        default: nil
        }
    }

    /// Text inside this node, atoms such as mentions as they read.
    public var plainText: String {
        if let text { return text }
        switch type {
        case "mention": return Self.mentionText(self)
        case "hardBreak": return "\n"
        case "inlineMath": return attribute("expression") ?? ""
        default: return content.map(\.plainText).joined()
        }
    }

    static func mentionText(_ node: PMNode) -> String {
        let kind = node.attribute("type") ?? "member"
        let prefix = ["issue", "project", "doc"].contains(kind) ? "" : "@"
        return prefix + (node.attribute("label") ?? node.attribute("id") ?? "")
    }
}

// MARK: - Markdown

extension PMNode {
    /// Markdown for showing the live document. It follows the editor's
    /// serializer for the common nodes but is for display only: what is saved
    /// is always the server's own serialization.
    public var markdown: String {
        Self.blocks(content).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func blocks(_ nodes: [PMNode]) -> String {
        nodes.map(block).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func block(_ node: PMNode) -> String {
        switch node.type {
        case "paragraph": return inline(node.content)
        case "heading":
            let level = max(1, min(6, Int(node.attribute("level") ?? "1") ?? 1))
            return String(repeating: "#", count: level) + " " + inline(node.content)
        case "blockquote":
            return blocks(node.content).split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")
        case "codeBlock":
            let code = node.content.map(\.plainText).joined()
            var fence = "```"
            while code.contains(fence) { fence += "`" }
            return fence + (node.attribute("language") ?? "") + "\n" + code + "\n" + fence
        case "horizontalRule": return "---"
        case "bulletList", "orderedList", "taskList": return list(node)
        case "image":
            guard let src = node.attribute("src"), !src.isEmpty, node.attributes["uploading"] != .bool(true) else { return "" }
            let alt = node.attribute("alt") ?? ""
            if let title = node.attribute("title"), !title.isEmpty { return "![\(alt)](\(src) \"\(title)\")" }
            return "![\(alt)](\(src))"
        case "fileCard":
            guard let href = node.attribute("href"), !href.isEmpty, node.attributes["uploading"] != .bool(true) else { return "" }
            let name = node.attribute("filename").flatMap { $0.isEmpty ? nil : $0 } ?? "file"
            return "!file[\(name)](\(href))"
        case "blockMath": return "$$\n" + (node.attribute("expression") ?? "") + "\n$$"
        case "table": return table(node)
        default: return node.content.isEmpty ? inline([node]) : blocks(node.content)
        }
    }

    private static func list(_ node: PMNode) -> String {
        var number = Int(node.attribute("start") ?? "1") ?? 1
        return node.content.map { item in
            let marker: String
            switch node.type {
            case "orderedList":
                marker = "\(number). "
                number += 1
            case "taskList": marker = item.attributes["checked"] == .bool(true) ? "- [x] " : "- [ ] "
            default: marker = "- "
            }
            let body = item.content.map(block).filter { !$0.isEmpty }.joined(separator: "\n")
            let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
            guard let first = lines.first else { return marker.trimmingCharacters(in: .whitespaces) }
            return ([marker + first] + lines.dropFirst().map { $0.isEmpty ? "" : "   " + $0 }).joined(separator: "\n")
        }
        .joined(separator: "\n")
    }

    private static func table(_ node: PMNode) -> String {
        let rows = node.content.map { row in
            row.content.map { cell in inline(cell.content.flatMap { $0.content.isEmpty ? [$0] : $0.content }) }
        }
        guard let header = rows.first else { return "" }
        let line = { (cells: [String]) in "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
        }
        return ([line(header), line(header.map { _ in "---" })] + rows.dropFirst().map(line)).joined(separator: "\n")
    }

    /// Inline content with marks opened and closed like prosemirror-markdown:
    /// a mark spanning several text nodes is written once, and whitespace at
    /// its edges stays outside the delimiters.
    private static func inline(_ nodes: [PMNode]) -> String {
        let order = ["link", "bold", "italic", "strike", "highlight", "code"]
        func rank(_ mark: Mark) -> Int { order.firstIndex(of: mark.type) ?? order.count }
        var output = ""
        var open: [Mark] = []
        func close(to count: Int) {
            while open.count > count {
                let mark = open.removeLast()
                let trailing = output.reversed().prefix { $0 == " " }.count
                if trailing > 0 { output.removeLast(trailing) }
                output += closing(mark) + String(repeating: " ", count: trailing)
            }
        }
        for node in nodes {
            let marks = node.marks.filter { delimiter($0) != nil }.sorted { rank($0) < rank($1) }
            var keep = 0
            while keep < open.count, keep < marks.count, open[keep] == marks[keep] { keep += 1 }
            close(to: keep)
            var text: String
            switch node.type {
            case "text": text = node.text ?? ""
            case "hardBreak": text = "  \n"
            case "mention":
                let kind = node.attribute("type") ?? "member"
                text = "[\(PMNode.mentionText(node))](mention://\(kind)/\(node.attribute("id") ?? ""))"
            case "inlineMath": text = "$" + (node.attribute("expression") ?? "") + "$"
            case "image": text = block(node)
            default: text = node.plainText
            }
            for mark in marks.dropFirst(keep) {
                let leading = text.prefix { $0 == " " }
                output += leading
                text.removeFirst(leading.count)
                output += opening(mark)
                open.append(mark)
            }
            output += text
        }
        close(to: 0)
        return output
    }

    private static func delimiter(_ mark: Mark) -> String? {
        switch mark.type {
        case "bold": "**"
        case "italic": "*"
        case "strike": "~~"
        case "highlight": "=="
        case "code": "`"
        case "link": ""
        default: nil
        }
    }

    private static func opening(_ mark: Mark) -> String { mark.type == "link" ? "[" : delimiter(mark) ?? "" }

    private static func closing(_ mark: Mark) -> String {
        guard mark.type == "link" else { return delimiter(mark) ?? "" }
        if case .string(let href) = mark.attributes["href"] { return "](\(href))" }
        return "]()"
    }
}
