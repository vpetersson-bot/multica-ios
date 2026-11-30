import MulticaKit
import SwiftUI

/// A plain-text Markdown editor with a formatting bar above the keyboard.
/// The bar applies `MarkdownCommand`s to the current selection; `upload`
/// adds a paperclip that uploads a file and embeds it at the caret.
struct MarkdownEditor: View {
    @Binding var text: String
    var placeholder: LocalizedStringKey = "Add a description…"
    var minHeight: CGFloat = 160
    /// Uploads a picked file; the editor embeds the returned attachment.
    var upload: ((PickedFile) async -> MulticaKit.Attachment?)?
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        #if os(iOS)
            editor
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        if focused {
                            formattingControls
                            Spacer()
                            Button("Done") { focused = false }
                                .fontWeight(.semibold)
                        }
                    }
                }
        #else
            // No software keyboard to sit above: the bar stays over the editor.
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) { formattingControls }
                    .buttonStyle(.borderless)
                editor
            }
        #endif
    }

    @ViewBuilder
    private var formattingControls: some View {
        MarkdownToolbar(apply: apply)
        if let upload {
            AttachmentMenu { file in
                if let attachment = await upload(file) { insert(attachment.markdownEmbed) }
            }
        }
    }

    private var editor: some View {
        TextEditor(text: $text, selection: $selection)
            .focused($focused)
            .font(.body)
            .frame(minHeight: minHeight)
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
    }

    private var selectedOffsets: Range<Int> {
        guard case .selection(let range)? = selection?.indices,
            range.lowerBound <= text.endIndex, range.upperBound <= text.endIndex
        else {
            let end = text.utf16.count
            return end..<end
        }
        return range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
    }

    private func apply(_ command: MarkdownCommand) {
        let result = command.apply(to: text, selection: selectedOffsets)
        text = result.text
        select(result.selection)
    }

    /// Inserts `snippet` at the caret, on its own line for block content.
    private func insert(_ snippet: String) {
        let offsets = selectedOffsets
        let start = String.Index(utf16Offset: offsets.lowerBound, in: text)
        let end = String.Index(utf16Offset: offsets.upperBound, in: text)
        let before = String(text[..<start])
        let spacer = before.isEmpty || before.hasSuffix("\n") ? "" : "\n"
        text = before + spacer + snippet + "\n" + String(text[end...])
        let caret = (before + spacer + snippet + "\n").utf16.count
        select(caret..<caret)
    }

    private func select(_ offsets: Range<Int>) {
        let lower = String.Index(utf16Offset: min(offsets.lowerBound, text.utf16.count), in: text)
        let upper = String.Index(utf16Offset: min(offsets.upperBound, text.utf16.count), in: text)
        selection = TextSelection(range: lower..<upper)
    }
}

/// The formatting buttons, shared by the description and comment editors.
struct MarkdownToolbar: View {
    let apply: (MarkdownCommand) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(MarkdownCommand.toolbarOrder, id: \.self) { command in
                    Button(command.title, systemImage: command.systemImage) { apply(command) }
                        .labelStyle(.iconOnly)
                }
            }
        }
    }
}

extension MarkdownCommand {
    static let toolbarOrder: [MarkdownCommand] = [
        .bold, .italic, .strikethrough, .heading, .bulletList, .numberedList, .checklist, .quote, .code, .codeBlock, .link,
    ]

    var title: LocalizedStringKey {
        switch self {
        case .bold: "Bold"
        case .italic: "Italic"
        case .strikethrough: "Strikethrough"
        case .code: "Code"
        case .codeBlock: "Code Block"
        case .link: "Link"
        case .heading: "Heading"
        case .bulletList: "Bulleted List"
        case .numberedList: "Numbered List"
        case .checklist: "Checklist"
        case .quote: "Quote"
        }
    }

    var systemImage: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .strikethrough: "strikethrough"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .codeBlock: "curlybraces"
        case .link: "link"
        case .heading: "textformat.size"
        case .bulletList: "list.bullet"
        case .numberedList: "list.number"
        case .checklist: "checklist"
        case .quote: "text.quote"
        }
    }
}
