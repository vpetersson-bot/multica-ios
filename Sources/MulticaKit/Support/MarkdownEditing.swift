import Foundation

/// Formatting commands for the Markdown toolbar above the keyboard. Each one
/// takes the text and the selected range and returns the new text with the
/// range to select afterwards, so the editor can keep the caret in place.
public enum MarkdownCommand: String, CaseIterable, Sendable {
    case bold, italic, strikethrough, code, link, heading, bulletList, numberedList, checklist, quote, codeBlock

    public struct Result: Equatable, Sendable {
        public var text: String
        /// Selection as UTF-16 offsets, which survive the text being replaced.
        public var selection: Range<Int>
    }

    /// Applies the command to `selection` (UTF-16 offsets into `text`).
    public func apply(to text: String, selection: Range<Int>) -> Result {
        let utf16 = text.utf16
        let lower = min(max(selection.lowerBound, 0), utf16.count)
        let upper = min(max(selection.upperBound, lower), utf16.count)
        let start = String.Index(utf16Offset: lower, in: text)
        let end = String.Index(utf16Offset: upper, in: text)
        switch self {
        case .bold: return wrap(text, start, end, "**", "**", placeholder: "bold")
        case .italic: return wrap(text, start, end, "_", "_", placeholder: "italic")
        case .strikethrough: return wrap(text, start, end, "~~", "~~", placeholder: "text")
        case .code: return wrap(text, start, end, "`", "`", placeholder: "code")
        case .codeBlock: return wrap(text, start, end, "```\n", "\n```", placeholder: "code")
        case .link:
            let label = String(text[start..<end])
            let before = String(text[..<start])
            let inserted = "[\(label.isEmpty ? "link" : label)](https://)"
            let urlStart = (before + "[\(label.isEmpty ? "link" : label)](").utf16.count
            return Result(
                text: before + inserted + String(text[end...]),
                selection: urlStart..<(urlStart + "https://".utf16.count))
        case .heading: return prefixLines(text, start, end) { _ in "## " }
        case .bulletList: return prefixLines(text, start, end) { _ in "- " }
        case .numberedList: return prefixLines(text, start, end) { "\($0 + 1). " }
        case .checklist: return prefixLines(text, start, end) { _ in "- [ ] " }
        case .quote: return prefixLines(text, start, end) { _ in "> " }
        }
    }

    private func wrap(
        _ text: String, _ start: String.Index, _ end: String.Index, _ open: String, _ close: String, placeholder: String
    ) -> Result {
        let selected = String(text[start..<end])
        let before = String(text[..<start])
        let after = String(text[end...])
        // Toggling off: the selection is already wrapped with these markers.
        if before.hasSuffix(open), after.hasPrefix(close), !selected.isEmpty {
            let trimmedBefore = String(before.dropLast(open.count))
            let lower = trimmedBefore.utf16.count
            return Result(
                text: trimmedBefore + selected + String(after.dropFirst(close.count)),
                selection: lower..<(lower + selected.utf16.count))
        }
        let body = selected.isEmpty ? placeholder : selected
        let lower = (before + open).utf16.count
        return Result(text: before + open + body + close + after, selection: lower..<(lower + body.utf16.count))
    }

    /// Prefixes every line the selection touches. Applying it again to lines
    /// that all carry the prefix removes it.
    private func prefixLines(_ text: String, _ start: String.Index, _ end: String.Index, prefix: (Int) -> String) -> Result {
        let lineStart = text[..<start].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
        let lineEnd = text[end...].firstIndex(of: "\n") ?? text.endIndex
        let lines = text[lineStart..<lineEnd].split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let prefixes = lines.indices.map(prefix)
        let allPrefixed = zip(lines, prefixes).allSatisfy { $0.hasPrefix($1) }
        let rewritten = zip(lines, prefixes).map { line, prefix in
            allPrefixed ? String(line.dropFirst(prefix.count)) : prefix + line
        }
        let block = rewritten.joined(separator: "\n")
        let before = String(text[..<lineStart])
        let lower = before.utf16.count
        let caret = lower + block.utf16.count
        let selection = lines.count == 1 && start == end ? caret..<caret : lower..<caret
        return Result(text: before + block + String(text[lineEnd...]), selection: selection)
    }
}

extension Attachment {
    /// The Markdown that embeds this upload in a description or comment, as
    /// the web editor writes it: an image for images, a link otherwise.
    public var markdownEmbed: String {
        let name = filename.replacingOccurrences(of: "]", with: ")").replacingOccurrences(of: "[", with: "(")
        return isImage ? "![\(name)](\(markdownLink))" : "[\(name)](\(markdownLink))"
    }
}
