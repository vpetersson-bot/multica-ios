import MulticaKit
import SwiftUI
import WidgetKit

@main
struct MulticaWidgets: WidgetBundle {
    var body: some Widget {
        InboxWidget()
        MyIssuesWidget()
    }
}

// MARK: - Timeline

// Qualified: MulticaKit has its own `TimelineEntry` (issue activity).
struct SnapshotEntry: WidgetKit.TimelineEntry {
    let date: Date
    /// nil when signed out or before the app's first refresh.
    let snapshot: WidgetSnapshot?
}

/// Reads what the app last wrote. Widgets don't call the server; the app
/// refreshes the snapshot while running and in background app refresh, and
/// reloads the timelines when it does.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let stored = WidgetSnapshot.load(from: SharedDefaults.store)
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview ? (stored ?? .preview) : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: Date(), snapshot: WidgetSnapshot.load(from: SharedDefaults.store))
        // Check back in a while in case the app refreshed without reloading us.
        completion(Timeline(entries: [entry], policy: .after(Date(timeIntervalSinceNow: 30 * 60))))
    }
}

// MARK: - Inbox

struct InboxWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "inbox", provider: SnapshotProvider()) { entry in
            InboxWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Inbox")
        .description("Unread notifications in your current workspace.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

struct InboxWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var link: URL { DeepLink.inbox(workspaceSlug: entry.snapshot?.workspaceSlug).url }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 0) {
                            Image(systemName: "tray")
                                .font(.caption)
                            Text(snapshot.inboxUnread, format: .number)
                                .font(.title3.bold())
                                .minimumScaleFactor(0.6)
                        }
                    }
                    .accessibilityLabel(Text("\(snapshot.inboxUnread) unread"))
                case .accessoryInline:
                    Label {
                        Text("\(snapshot.inboxUnread) unread")
                    } icon: {
                        Image(systemName: "tray")
                    }
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Inbox", systemImage: "tray")
                            .font(.headline)
                            .widgetAccentable()
                        Text("\(snapshot.inboxUnread) unread")
                        Text(snapshot.workspaceName)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                default:
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Inbox", systemImage: "tray")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                        Spacer(minLength: 0)
                        Text(snapshot.inboxUnread, format: .number)
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text("unread")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(snapshot.workspaceName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            } else {
                SignedOutView()
            }
        }
        .widgetURL(link)
    }
}

// MARK: - My issues

struct MyIssuesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "my-issues", provider: SnapshotProvider()) { entry in
            MyIssuesWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("My Issues")
        .description("Open issues assigned to you, most urgent first.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
    }
}

struct MyIssuesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var rows: Int {
        switch family {
        case .systemLarge: 6
        case .systemMedium: 3
        default: 0
        }
    }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 0) {
                            Image(systemName: "checklist").font(.caption)
                            Text(snapshot.openIssueCount, format: .number).font(.title3.bold()).minimumScaleFactor(0.6)
                        }
                    }
                    .accessibilityLabel(Text("\(snapshot.openIssueCount) open issues"))
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 2) {
                        Label("\(snapshot.openIssueCount) open", systemImage: "checklist")
                            .font(.headline)
                            .widgetAccentable()
                        ForEach(snapshot.openIssues.prefix(2)) { issue in
                            Text(issue.title).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .systemSmall:
                    VStack(alignment: .leading, spacing: 4) {
                        Label("My Issues", systemImage: "checklist")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                        Spacer(minLength: 0)
                        Text(snapshot.openIssueCount, format: .number)
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                        Text("open")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let top = snapshot.openIssues.first {
                            Text(top.title).font(.caption).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                default:
                    list(snapshot)
                }
            } else {
                SignedOutView()
            }
        }
        .widgetURL(DeepLink.myIssues(workspaceSlug: entry.snapshot?.workspaceSlug).url)
    }

    private func list(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("My Issues", systemImage: "checklist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                Spacer()
                Text("\(snapshot.openIssueCount) open")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if snapshot.openIssues.isEmpty {
                Spacer()
                Text("Nothing assigned to you. Enjoy the quiet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(snapshot.openIssues.prefix(rows)) { issue in
                    Link(destination: DeepLink.issue(workspaceSlug: snapshot.workspaceSlug, issue: issue.identifier).url) {
                        IssueLine(issue: issue)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct IssueLine: View {
    let issue: WidgetSnapshot.IssueSummary

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.footnote)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(issue.title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Text(issue.identifier)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch issue.status {
        case "in_progress": "circle.lefthalf.filled"
        case "in_review": "circle.badge.checkmark"
        case "blocked": "exclamationmark.circle"
        case "backlog": "circle.dotted"
        default: "circle"
        }
    }

    private var color: Color {
        switch issue.priority {
        case "urgent": .red
        case "high": .orange
        case "medium": .yellow
        default: .secondary
        }
    }
}

private struct SignedOutView: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.title2)
            Text("Open Multica to sign in")
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
    }
}

#Preview("Inbox", as: .systemSmall) {
    InboxWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .preview)
}

#Preview("My Issues", as: .systemMedium) {
    MyIssuesWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .preview)
}
