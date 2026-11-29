import Foundation

/// Link handling the Markdown renderer needs on top of `AttributedString`'s
/// inline parser, matching the web editor: bare URLs become links, and links
/// written without a scheme open over HTTPS.
public enum MarkdownLinks {
    /// UTF-16 ranges of bare `http(s)://` and `www.` URLs in `text`, without
    /// trailing sentence punctuation or an unbalanced closing parenthesis.
    public static func bareURLRanges(in text: String) -> [Range<Int>] {
        let utf16 = Array(text.utf16)
        var ranges: [Range<Int>] = []
        var index = 0
        while index < utf16.count {
            guard startsURL(utf16, at: index), index == 0 || isBoundary(utf16[index - 1]) else {
                index += 1
                continue
            }
            var end = index
            while end < utf16.count, !isTerminator(utf16[end]) { end += 1 }
            end = trimmed(utf16, start: index, end: end)
            if end > index + minimumLength(utf16, at: index) {
                ranges.append(index..<end)
            }
            index = max(end, index + 1)
        }
        return ranges
    }

    /// The URL a bare match or a scheme-less Markdown link should open.
    public static func url(for text: String) -> URL? {
        let candidate = text.lowercased().hasPrefix("www.") ? "https://" + text : text
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https", url.host?.isEmpty == false
        else { return nil }
        return url
    }

    /// Gives a scheme to links like `[docs](example.com/docs)`, which would
    /// otherwise open nothing. Links with a scheme, anchors and paths are kept.
    public static func normalized(_ url: URL) -> URL {
        guard url.scheme == nil else { return url }
        let text = url.absoluteString
        guard !text.hasPrefix("/"), !text.hasPrefix("#"), !text.hasPrefix("."),
            let host = text.split(separator: "/").first, host.contains("."), !host.contains(" ")
        else { return url }
        return URL(string: "https://" + text) ?? url
    }

    /// The issue a `mention://issue/<id>` link points at, as the web writes
    /// issue references (`[MUL-123](mention://issue/<id>)`).
    public static func mentionedIssueID(_ url: URL) -> String? {
        guard url.scheme == "mention", url.host == "issue" else { return nil }
        let id = url.pathComponents.dropFirst().first ?? ""
        return id.isEmpty ? nil : id
    }

    private static let http = Array("http://".utf16)
    private static let https = Array("https://".utf16)
    private static let www = Array("www.".utf16)

    private static func startsURL(_ text: [UInt16], at index: Int) -> Bool {
        hasPrefix(text, http, at: index) || hasPrefix(text, https, at: index) || hasPrefix(text, www, at: index)
    }

    private static func minimumLength(_ text: [UInt16], at index: Int) -> Int {
        if hasPrefix(text, https, at: index) { return https.count }
        if hasPrefix(text, http, at: index) { return http.count }
        return www.count
    }

    private static func hasPrefix(_ text: [UInt16], _ prefix: [UInt16], at index: Int) -> Bool {
        guard index + prefix.count <= text.count else { return false }
        for (offset, unit) in prefix.enumerated() where lowercased(text[index + offset]) != unit { return false }
        return true
    }

    private static func lowercased(_ unit: UInt16) -> UInt16 {
        (65...90).contains(unit) ? unit + 32 : unit
    }

    /// Whitespace and characters that can't appear unescaped in a URL end it.
    private static func isTerminator(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x20, 0x09, 0x0A, 0x0D, 0x3C, 0x3E, 0x22, 0x60, 0x7B, 0x7D, 0x7C, 0x5C, 0x5E: true
        default: unit == 0xA0 || unit == 0x3000
        }
    }

    /// A URL starts at the beginning of text or after something that isn't
    /// part of a word, so `xhttp://` and `foo@www.x` aren't matched.
    private static func isBoundary(_ unit: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return true }
        return !(CharacterSet.alphanumerics.contains(scalar) || unit == 0x40 || unit == 0x2F || unit == 0x2E)
    }

    private static func trimmed(_ text: [UInt16], start: Int, end: Int) -> Int {
        var end = end
        while end > start {
            let last = text[end - 1]
            if [0x2E, 0x2C, 0x3A, 0x3B, 0x21, 0x3F, 0x27, 0x2A, 0x5F, 0x7E].contains(last) {
                end -= 1
            } else if last == 0x29 {
                // Keep a ")" only when it closes a "(" inside the URL, as in Wikipedia links.
                let opens = text[start..<end].filter { $0 == 0x28 }.count
                let closes = text[start..<end].filter { $0 == 0x29 }.count
                if closes > opens { end -= 1 } else { break }
            } else {
                break
            }
        }
        return end
    }
}
