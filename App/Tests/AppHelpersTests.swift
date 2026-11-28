import Foundation
import SwiftUI
import Testing

@testable import Multica

@MainActor
@Suite("App helpers")
struct AppHelpersTests {
    @Test func dueDatesRoundTripInTheLocalTimeZone() throws {
        let date = try #require(DueDate.parse("2026-12-24"))
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        #expect(components.year == 2026)
        #expect(components.month == 12)
        #expect(components.day == 24)
        #expect(DueDate.format(date) == "2026-12-24")
    }

    @Test func initialsUseFirstTwoWords() {
        #expect(Avatar.initials("Ada Lovelace King") == "AL")
        #expect(Avatar.initials("cher") == "C")
        #expect(Avatar.initials("") == "")
    }

    @Test func avatarColorIsStableForAName() {
        #expect(Avatar.color(for: "Ada") == Avatar.color(for: "Ada"))
    }

    @Test func runTimersReadLikeAClock() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(TaskStatusLabel.elapsed(from: start, to: start.addingTimeInterval(247)) == "4:07")
        #expect(TaskStatusLabel.elapsed(from: start, to: start.addingTimeInterval(3729)) == "1:02:09")
        #expect(TaskStatusLabel.elapsed(from: start, to: start.addingTimeInterval(-5)) == "0:00")
    }

    @Test func mentionLinksRenderAsPlainText() {
        let text = MarkdownText.attributed("Hi [@Ada](mention://member/123) see [docs](https://example.com)")
        let links = text.runs.compactMap(\.link)
        #expect(links == [URL(string: "https://example.com")!])
    }
}
