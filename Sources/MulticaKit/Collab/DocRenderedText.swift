import Foundation

/// A doc's text as the web editor renders it, which is what discussion
/// anchors quote and are found in (`indexCommentText`): each block's text,
/// blocks separated by one newline, no Markdown syntax.
public struct DocRenderedText: Equatable, Sendable {
    public struct Block: Equatable, Sendable, Identifiable {
        public var id: Int { index }
        public var index: Int
        public var text: String
        /// UTF-16 offsets of `text` in the whole rendered text.
        public var range: Range<Int>
    }

    public var text: String
    public var blocks: [Block]

    init(blockTexts: [String]) {
        var text = ""
        var blocks: [Block] = []
        for value in blockTexts where !value.isEmpty {
            if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
            let start = text.utf16.count
            text += value
            blocks.append(Block(index: blocks.count, text: value, range: start..<text.utf16.count))
        }
        self.text = text
        self.blocks = blocks
    }

    /// The anchor quoting `block` whole, with its surroundings as context.
    public func anchor(for block: Block) -> DocAnchor? {
        DocAnchor(selecting: block.range, in: text)
    }

    /// From the live document.
    public init(document: PMNode) {
        var texts: [String] = []
        Self.collect(document, into: &texts)
        self.init(blockTexts: texts)
    }

    private static let blockTypes: Set<String> = [
        "paragraph", "heading", "codeBlock", "listItem", "taskItem", "blockquote", "tableRow",
    ]

    private static func collect(_ node: PMNode, into texts: inout [String]) {
        // A block holding only inline content is one entry; containers recurse.
        if node.content.allSatisfy({ !blockTypes.contains($0.type) && !$0.isContainer }) && blockTypes.contains(node.type) {
            texts.append(node.content.map(\.plainText).joined())
            return
        }
        for child in node.content { collect(child, into: &texts) }
    }

    /// From stored Markdown, for docs read without a live session.
    public init(markdown: String) {
        var texts: [String] = []
        for block in MarkdownParser.blocks(markdown) {
            switch block {
            case .heading(_, let text), .listItem(_, let text, _): texts.append(Self.inline(text))
            case .quote(let text): texts.append(Self.inline(text))
            case .code(_, let text): texts.append(text)
            case .rule, .image: break
            case .paragraph(let text):
                var lines: [String] = []
                for line in text.components(separatedBy: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("|") {
                        if !lines.isEmpty { texts.append(Self.inline(lines.joined(separator: "\n"))) }
                        lines.removeAll()
                        let cells = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|")
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                        if cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { continue }
                        texts.append(contentsOf: cells.map(Self.inline))
                    } else {
                        lines.append(line)
                    }
                }
                if !lines.isEmpty { texts.append(Self.inline(lines.joined(separator: "\n"))) }
            }
        }
        self.init(blockTexts: texts)
    }

    /// Inline Markdown as it reads: delimiters, link targets and images dropped.
    static func inline(_ source: String) -> String {
        let chars = Array(source)
        var output = ""
        var index = 0
        func isWord(_ at: Int) -> Bool { at >= 0 && at < chars.count && (chars[at].isLetter || chars[at].isNumber) }
        while index < chars.count {
            let char = chars[index]
            switch char {
            case "\\" where index + 1 < chars.count:
                if chars[index + 1] == "\n" { output.append("\n") } else { output.append(chars[index + 1]) }
                index += 2
            case "`":
                let ticks = chars[index...].prefix { $0 == "`" }.count
                let fence = String(repeating: "`", count: ticks)
                let rest = String(chars[(index + ticks)...])
                if let close = rest.range(of: fence) {
                    output += rest[..<close.lowerBound]
                    index += ticks + rest.distance(from: rest.startIndex, to: close.upperBound)
                } else {
                    output += fence
                    index += ticks
                }
            case "!" where index + 1 < chars.count && chars[index + 1] == "[":
                // An image has no text; a file card reads as its name.
                if let (_, end) = link(chars, at: index + 1) {
                    index = end
                } else {
                    output.append(char)
                    index += 1
                }
            case "!" where source.dropFirst(index).hasPrefix("!file["):
                if let (label, end) = link(chars, at: index + 5) {
                    output += inline(label)
                    index = end
                } else {
                    output.append(char)
                    index += 1
                }
            case "[":
                if let (label, end) = link(chars, at: index) {
                    output += inline(label)
                    index = end
                } else {
                    output.append(char)
                    index += 1
                }
            case "*", "~", "=":
                let run = chars[index...].prefix { $0 == char }.count
                if char == "*" || run >= 2 {
                    index += run
                } else {
                    output.append(char)
                    index += 1
                }
            case "_" where !(isWord(index - 1) && isWord(index + 1)):
                index += 1
            case " " where source.dropFirst(index).hasPrefix("  \n"):
                index += 2
            default:
                output.append(char)
                index += 1
            }
        }
        return output
    }

    /// `[label](target)` starting at `start`: the label and the index after it.
    private static func link(_ chars: [Character], at start: Int) -> (String, Int)? {
        guard start < chars.count, chars[start] == "[" else { return nil }
        var depth = 0
        var index = start
        while index < chars.count {
            if chars[index] == "\\" {
                index += 2
                continue
            }
            if chars[index] == "[" { depth += 1 }
            if chars[index] == "]" {
                depth -= 1
                if depth == 0 { break }
            }
            index += 1
        }
        guard index + 1 < chars.count, chars[index + 1] == "(" else { return nil }
        guard let close = chars[(index + 1)...].firstIndex(of: ")") else { return nil }
        return (String(chars[(start + 1)..<index]), close + 1)
    }
}

extension PMNode {
    var isContainer: Bool {
        ["bulletList", "orderedList", "taskList", "blockquote", "table", "tableRow", "tableCell", "tableHeader", "listItem", "taskItem"]
            .contains(type)
    }
}
