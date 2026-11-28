import Testing

@testable import MulticaKit

@Suite("Markdown blocks")
struct MarkdownTests {
    @Test func parsesTheCommonBlocks() {
        let source = """
            ## Context

            Make it **native**.
            Second line.

            - Property chips
              - Nested
            1. First
            - [ ] Todo
            - [x] Done

            > Quoted
            > text

            ```swift
            let x = 1
            ```
            ---
            #NotAHeading
            """
        #expect(
            MarkdownParser.blocks(source) == [
                .heading(level: 2, text: "Context"),
                .paragraph("Make it **native**.\nSecond line."),
                .listItem(marker: .bullet, text: "Property chips", indent: 0),
                .listItem(marker: .bullet, text: "Nested", indent: 1),
                .listItem(marker: .number(1), text: "First", indent: 0),
                .listItem(marker: .task(done: false), text: "Todo", indent: 0),
                .listItem(marker: .task(done: true), text: "Done", indent: 0),
                .quote("Quoted\ntext"),
                .code(language: "swift", text: "let x = 1"),
                .rule,
                .paragraph("#NotAHeading"),
            ])
    }

    @Test func unterminatedCodeFenceKeepsItsContent() {
        #expect(MarkdownParser.blocks("```\nlet a = 1") == [.code(language: nil, text: "let a = 1")])
    }

    @Test func plainTextIsOneParagraph() {
        #expect(MarkdownParser.blocks("Hello") == [.paragraph("Hello")])
    }
}
