import Foundation

/// Block-level structure of a Markdown document.
///
/// SwiftUI's `AttributedString(markdown:)` only styles inline syntax well, so
/// the app splits text into blocks here and renders each block natively,
/// passing the inline text of each block to `AttributedString`.
public enum MarkdownBlock: Hashable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case listItem(marker: ListMarker, text: String, indent: Int)
    case quote(String)
    case code(language: String?, text: String)
    case rule
    /// `![alt](url)`, lifted out of its paragraph so it can render as a picture.
    case image(alt: String, url: String)

    public enum ListMarker: Hashable, Sendable {
        case bullet
        case number(Int)
        case task(done: Bool)
    }
}

public enum MarkdownParser {
    public static func blocks(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var code: (language: String?, lines: [String])?

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph.removeAll()
            }
        }
        func flushQuote() {
            if !quote.isEmpty {
                blocks.append(.quote(quote.joined(separator: "\n")))
                quote.removeAll()
            }
        }

        for rawLine in source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if var open = code {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(language: open.language, text: open.lines.joined(separator: "\n")))
                    code = nil
                } else {
                    open.lines.append(rawLine)
                    code = open
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flushParagraph()
                flushQuote()
                let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                code = (language.isEmpty ? nil : language, [])
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                flushQuote()
                continue
            }
            if trimmed.hasPrefix(">") {
                flushParagraph()
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            flushQuote()

            if let heading = heading(trimmed) {
                flushParagraph()
                blocks.append(heading)
            } else if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.rule)
            } else if let item = listItem(rawLine) {
                flushParagraph()
                blocks.append(item)
            } else if let pieces = imagePieces(trimmed) {
                for piece in pieces {
                    switch piece {
                    case .text(let text):
                        paragraph.append(text)
                    case .image(let alt, let url):
                        flushParagraph()
                        blocks.append(.image(alt: alt, url: url))
                    }
                }
            } else {
                paragraph.append(trimmed)
            }
        }
        if let open = code { blocks.append(.code(language: open.language, text: open.lines.joined(separator: "\n"))) }
        flushParagraph()
        flushQuote()
        return blocks
    }

    private enum InlinePiece {
        case text(String)
        case image(alt: String, url: String)
    }

    /// Splits a line into text and images; nil when the line has no image.
    private static func imagePieces(_ line: String) -> [InlinePiece]? {
        // `![alt](url)`, `![alt](<url>)` or `![alt](url "title")`.
        guard line.contains("!["),
            let pattern = try? NSRegularExpression(pattern: #"!\[([^\]]*)\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)"#)
        else { return nil }
        let whole = NSRange(line.startIndex..., in: line)
        let matches = pattern.matches(in: line, range: whole)
        guard !matches.isEmpty else { return nil }
        var pieces: [InlinePiece] = []
        var cursor = line.startIndex
        func addText(_ text: Substring) {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { pieces.append(.text(trimmed)) }
        }
        for match in matches {
            guard let range = Range(match.range, in: line), let alt = Range(match.range(at: 1), in: line),
                let url = Range(match.range(at: 2), in: line)
            else { continue }
            addText(line[cursor..<range.lowerBound])
            pieces.append(.image(alt: String(line[alt]), url: String(line[url])))
            cursor = range.upperBound
        }
        addText(line[cursor...])
        return pieces
    }

    private static func heading(_ line: String) -> MarkdownBlock? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return .heading(level: hashes, text: line.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ line: String) -> MarkdownBlock? {
        let leading = line.prefix { $0 == " " || $0 == "\t" }
        let indent = leading.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
        let body = line.dropFirst(leading.count)
        if let first = body.first, "-*+".contains(first), body.dropFirst().first == " " {
            let text = String(body.dropFirst(2))
            for (prefix, done) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where text.hasPrefix(prefix) {
                return .listItem(marker: .task(done: done), text: String(text.dropFirst(4)), indent: indent)
            }
            return .listItem(marker: .bullet, text: text, indent: indent)
        }
        let digits = body.prefix { $0.isNumber }
        if !digits.isEmpty, let number = Int(digits) {
            let rest = body.dropFirst(digits.count)
            if (rest.first == "." || rest.first == ")"), rest.dropFirst().first == " " {
                return .listItem(marker: .number(number), text: String(rest.dropFirst(2)), indent: indent)
            }
        }
        return nil
    }
}
