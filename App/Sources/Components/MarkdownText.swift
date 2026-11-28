import MulticaKit
import SwiftUI

/// Renders issue, comment and chat Markdown with native views.
///
/// Blocks (headings, lists, task lists, quotes, code, rules) come from
/// `MarkdownParser`; inline syntax inside each block (emphasis, links, inline
/// code) is styled by `AttributedString`. Mention links (`mention://…`) render
/// as emphasized text rather than links.
struct MarkdownText: View {
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownParser.blocks(source).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .tint(.accentColor)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.attributed(text))
                .font(level <= 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
                .padding(.top, 4)
        case .paragraph(let text):
            Text(Self.attributed(text))
        case .listItem(let marker, let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                switch marker {
                case .bullet:
                    Text("•").foregroundStyle(.secondary)
                case .number(let number):
                    Text("\(number).").monospacedDigit().foregroundStyle(.secondary)
                case .task(let done):
                    Image(systemName: done ? "checkmark.square.fill" : "square")
                        .foregroundStyle(done ? Color.accentColor : Color.secondary)
                        .accessibilityLabel(done ? "Done" : "Not done")
                }
                Text(Self.attributed(text))
                    .strikethrough(marker == .task(done: true), color: .secondary)
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .quote(let text):
            Text(Self.attributed(text))
                .foregroundStyle(.secondary)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(.tertiary).frame(width: 3)
                }
        case .code(_, let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.callout.monospaced())
                    .padding(10)
            }
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .rule:
            Divider()
        }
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
