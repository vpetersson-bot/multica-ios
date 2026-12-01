import MulticaKit
import SwiftUI

/// Renders issue, comment and chat Markdown with native views.
///
/// Blocks (headings, lists, task lists, quotes, code, rules) come from
/// `MarkdownParser`; inline syntax inside each block (emphasis, links, inline
/// code) is styled by `AttributedString`. Bare URLs become links, as on the web.
/// Images open in the full-screen viewer (`RemoteImageView`). Issue mentions
/// (`mention://issue/…`) open the issue; other mentions render as emphasized text.
struct MarkdownText: View {
    let source: String
    @Environment(\.multicaServer) private var server
    @State private var mentionedIssue: MentionedIssue?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownParser.blocks(source).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .tint(.accentColor)
        .environment(
            \.openURL,
            OpenURLAction { url in
                if let id = MarkdownLinks.mentionedIssueID(url) {
                    Task { @MainActor in mentionedIssue = MentionedIssue(id: id) }
                    return .handled
                }
                return .systemAction(MarkdownLinks.normalized(url))
            }
        )
        .sheet(item: $mentionedIssue) { issue in
            NavigationStack {
                IssueDetailView(issueID: issue.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { mentionedIssue = nil }
                        }
                    }
            }
            .macSheetFrame()
        }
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
            // Only code is selectable: on iOS, text selection on a `Text` stops
            // its links from opening.
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .padding(10)
            }
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .rule:
            Divider()
        case .image(let alt, let url):
            RemoteImageView(source: ImageSource(reference: url, server: server), title: alt)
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
            guard let link = run.link else { continue }
            if link.scheme == "mention" {
                result[run.range].font = .body.weight(.semibold)
                result[run.range].foregroundColor = .accentColor
                // Only issue mentions go somewhere; people and squads stay text.
                if MarkdownLinks.mentionedIssueID(link) == nil { result[run.range].link = nil }
            } else {
                result[run.range].link = MarkdownLinks.normalized(link)
            }
        }
        autolink(&result)
        return result
    }

    /// Links bare URLs that aren't already inside a link or inline code.
    private static func autolink(_ text: inout AttributedString) {
        let plain = String(text.characters)
        for match in MarkdownLinks.bareURLRanges(in: plain) {
            let nsRange = NSRange(location: match.lowerBound, length: match.count)
            guard let range = Range(nsRange, in: text), let url = MarkdownLinks.url(for: String(text[range].characters))
            else { continue }
            let alreadyStyled = text[range].runs.contains { run in
                run.link != nil || run.inlinePresentationIntent?.contains(.code) == true
            }
            if !alreadyStyled { text[range].link = url }
        }
    }
}

/// An issue opened from a mention, presented as a sheet.
private struct MentionedIssue: Identifiable {
    let id: String
}
