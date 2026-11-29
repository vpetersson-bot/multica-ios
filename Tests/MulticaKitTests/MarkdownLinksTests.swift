import Foundation
import Testing

@testable import MulticaKit

@Suite("Markdown links")
struct MarkdownLinksTests {
    private func matches(_ text: String) -> [String] {
        let utf16 = Array(text.utf16)
        return MarkdownLinks.bareURLRanges(in: text).map { String(utf16CodeUnits: Array(utf16[$0]), count: $0.count) }
    }

    @Test func findsBareURLs() {
        #expect(matches("See https://multica.ai/docs for more") == ["https://multica.ai/docs"])
        #expect(matches("http://localhost:8080/api?x=1&y=2") == ["http://localhost:8080/api?x=1&y=2"])
        #expect(matches("Two: https://a.com and www.b.org/path.") == ["https://a.com", "www.b.org/path"])
    }

    @Test func dropsTrailingPunctuationButKeepsBalancedParentheses() {
        #expect(matches("Open https://example.com/a, then https://example.com/b.") == ["https://example.com/a", "https://example.com/b"])
        #expect(matches("(see https://example.com/x)") == ["https://example.com/x"])
        #expect(
            matches("https://en.wikipedia.org/wiki/Swift_(programming_language)") == [
                "https://en.wikipedia.org/wiki/Swift_(programming_language)"
            ])
        #expect(matches("**https://example.com**") == ["https://example.com"])
    }

    @Test func ignoresNonURLs() {
        #expect(matches("no links here").isEmpty)
        #expect(matches("https://").isEmpty)
        #expect(matches("xhttps://example.com").isEmpty)
        #expect(matches("mail me at me@www.example.com").isEmpty)
    }

    @Test func handlesNonASCIIText() {
        #expect(matches("Läs mer på https://exempel.se/sida 👍") == ["https://exempel.se/sida"])
    }

    @Test func urlForAMatchAddsHTTPSToWWW() {
        #expect(MarkdownLinks.url(for: "www.example.com/a")?.absoluteString == "https://www.example.com/a")
        #expect(MarkdownLinks.url(for: "https://example.com")?.absoluteString == "https://example.com")
        #expect(MarkdownLinks.url(for: "ftp://example.com") == nil)
    }

    @Test func normalizesSchemelessLinks() {
        #expect(MarkdownLinks.normalized(URL(string: "example.com/docs")!).absoluteString == "https://example.com/docs")
        #expect(MarkdownLinks.normalized(URL(string: "https://example.com")!).absoluteString == "https://example.com")
        #expect(MarkdownLinks.normalized(URL(string: "mention://issue/1")!).absoluteString == "mention://issue/1")
        #expect(MarkdownLinks.normalized(URL(string: "/relative/path")!).absoluteString == "/relative/path")
        #expect(MarkdownLinks.normalized(URL(string: "#anchor")!).absoluteString == "#anchor")
    }

    @Test func readsIssueMentions() {
        #expect(MarkdownLinks.mentionedIssueID(URL(string: "mention://issue/01a2-ff")!) == "01a2-ff")
        #expect(MarkdownLinks.mentionedIssueID(URL(string: "mention://member/u1")!) == nil)
        #expect(MarkdownLinks.mentionedIssueID(URL(string: "mention://issue/")!) == nil)
        #expect(MarkdownLinks.mentionedIssueID(URL(string: "https://issue/x")!) == nil)
    }
}
