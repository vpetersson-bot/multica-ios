import SwiftUI

/// Renders issue and comment Markdown with native text styling.
///
/// Block-level structure (paragraphs, lists, code fences) is kept by parsing
/// with `.inlineOnlyPreservingWhitespace`; links, emphasis and inline code are
/// styled. Mention links (`mention://…`) render as plain emphasized text.
struct MarkdownText: View {
    let source: String

    var body: some View {
        Text(Self.attributed(source))
            .textSelection(.enabled)
            .tint(.accentColor)
    }

    static func attributed(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard var result = try? AttributedString(markdown: source, options: options) else {
            return AttributedString(source)
        }
        for run in result.runs {
            if let link = run.link, link.scheme == "mention" {
                result[run.range].link = nil
                result[run.range].font = .body.weight(.semibold)
                result[run.range].foregroundColor = .accentColor
            }
        }
        return result
    }
}
