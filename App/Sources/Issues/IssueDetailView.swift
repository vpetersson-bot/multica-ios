import MulticaKit
import SwiftUI

struct IssueDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: IssueDetailStore?
    @State private var draft = ""
    @State private var replyTo: TimelineEntry?
    @State private var editingDueDate = false
    @FocusState private var composerFocused: Bool

    let issueID: String
    var onChange: @MainActor (MulticaKit.Issue) -> Void = { _ in }

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if store == nil {
                store = IssueDetailStore(api: session.api, issueID: issueID, onIssueChanged: onChange)
            }
            await store?.refresh()
        }
    }

    @ViewBuilder
    private func content(_ store: IssueDetailStore) -> some View {
        LoadingContent(state: store.issue, retry: store.refresh) { issue in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(issue)
                    properties(issue, store: store)
                    if let description = issue.description, !description.isEmpty {
                        MarkdownText(source: description)
                            .font(.body)
                    }
                    if !issue.blockedBy.isEmpty || !issue.blocking.isEmpty {
                        relations(issue)
                    }
                    IssueRunsSection(issueID: issueID)
                    Divider()
                    TimelineSection(store: store, replyTo: $replyTo, composerFocused: $composerFocused)
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await store.refresh() }
            .safeAreaInset(edge: .bottom) {
                CommentComposer(text: $draft, replyTo: $replyTo, isSending: store.isSendingComment, focused: $composerFocused) {
                    let text = draft
                    let parent = replyTo?.id
                    if await store.addComment(text, parentID: parent) {
                        draft = ""
                        replyTo = nil
                    }
                }
            }
            .navigationTitle(issue.identifier)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: issue.identifier + " " + issue.title)
                }
            }
        }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func header(_ issue: MulticaKit.Issue) -> some View {
        Text(issue.title)
            .font(.title2.bold())
            .textSelection(.enabled)
    }

    private func properties(_ issue: MulticaKit.Issue, store: IssueDetailStore) -> some View {
        let status = directory.statusDefinition(for: issue.status)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Status", selection: Binding(get: { issue.status }, set: { new in Task { await store.setStatus(new) } })) {
                        ForEach(directory.orderedStatuses) { definition in
                            Label {
                                Text(definition.name)
                            } icon: {
                                StatusIcon(definition: definition)
                            }
                            .tag(definition.key)
                        }
                    }
                } label: {
                    PropertyChip {
                        StatusIcon(definition: status)
                    } text: {
                        Text(status.name)
                    }
                }

                Menu {
                    Picker("Priority", selection: Binding(get: { issue.priority }, set: { new in Task { await store.setPriority(new) } })) {
                        ForEach(IssuePriority.allCases, id: \.self) { priority in
                            Label {
                                Text(priority.displayName)
                            } icon: {
                                PriorityIcon(priority: priority)
                            }
                            .tag(priority)
                        }
                    }
                } label: {
                    PropertyChip {
                        PriorityIcon(priority: issue.priority)
                    } text: {
                        Text(issue.priority.displayName)
                    }
                }

                AssigneeMenu(current: issue.assignee) { assignee in
                    Task { await store.setAssignee(assignee) }
                }

                Menu {
                    Button("No Project") { Task { await store.setProject(nil) } }
                    ForEach(directory.projects.filter { $0.archivedAt == nil }) { project in
                        Button(project.title) { Task { await store.setProject(project.id) } }
                    }
                } label: {
                    PropertyChip {
                        Image(systemName: "square.stack.3d.up")
                    } text: {
                        Text(issue.projectID.flatMap { directory.project(id: $0)?.title } ?? String(localized: "Project"))
                    }
                }

                Button {
                    editingDueDate = true
                } label: {
                    PropertyChip {
                        Image(systemName: "calendar")
                    } text: {
                        Text(
                            issue.dueDate.flatMap(DueDate.parse)?.formatted(.dateTime.month(.abbreviated).day())
                                ?? String(localized: "Due date"))
                    }
                }
                .sheet(isPresented: $editingDueDate) {
                    DueDateSheet(initial: issue.dueDate.flatMap(DueDate.parse)) { date in
                        Task { await store.setDueDate(date.map(DueDate.format)) }
                    }
                    .presentationDetents([.medium, .large])
                }

                ForEach(issue.labels) { LabelChip(label: $0) }
            }
            .buttonStyle(.plain)
        }
        .scrollClipDisabled()
    }

    private func relations(_ issue: MulticaKit.Issue) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(issue.blockedBy) { blocker in
                NavigationLink(value: IssueRoute(id: blocker.id)) {
                    Label {
                        Text("Blocked by \(blocker.identifier) · \(blocker.title)").lineLimit(1)
                    } icon: {
                        Image(systemName: blocker.closed == true ? "checkmark.circle" : "exclamationmark.octagon")
                            .foregroundStyle(blocker.closed == true ? .green : .red)
                    }
                }
            }
            ForEach(issue.blocking) { blocked in
                NavigationLink(value: IssueRoute(id: blocked.id)) {
                    Label("Blocking \(blocked.identifier) · \(blocked.title)", systemImage: "arrow.turn.down.right")
                        .lineLimit(1)
                }
            }
        }
        .font(.subheadline)
    }
}

struct PropertyChip<Icon: View, Content: View>: View {
    @ViewBuilder var icon: Icon
    @ViewBuilder var text: Content

    var body: some View {
        HStack(spacing: 6) {
            icon
            text.lineLimit(1)
        }
        .font(.subheadline)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.fill.tertiary, in: Capsule())
        .contentShape(Capsule())
    }
}

struct AssigneeMenu: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let current: ActorRef?
    let onSelect: (ActorRef?) -> Void

    var body: some View {
        Menu {
            Button("Unassigned", systemImage: "person.crop.circle.badge.xmark") { onSelect(nil) }
            Section("Agents") {
                ForEach(directory.agents.filter { !$0.isArchived }) { agent in
                    Button(agent.name) { onSelect(ActorRef(type: .agent, id: agent.id)) }
                }
            }
            if !directory.squads.isEmpty {
                Section("Squads") {
                    ForEach(directory.squads) { squad in
                        Button(squad.name) { onSelect(ActorRef(type: .squad, id: squad.id)) }
                    }
                }
            }
            Section("Members") {
                ForEach(directory.members.filter { $0.role != .guest }) { member in
                    Button(member.name) { onSelect(ActorRef(type: .member, id: member.userID)) }
                }
            }
        } label: {
            PropertyChip {
                if let current {
                    Avatar(
                        name: directory.name(of: current.type, id: current.id),
                        url: directory.avatarURL(of: current.type, id: current.id),
                        isAgent: current.type == .agent, size: 18)
                } else {
                    Image(systemName: "person.crop.circle.dashed")
                }
            } text: {
                Text(current.map { directory.name(of: $0.type, id: $0.id) } ?? String(localized: "Assignee"))
            }
        }
    }
}

struct DueDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    let onSave: (Date?) -> Void

    init(initial: Date?, onSave: @escaping (Date?) -> Void) {
        _date = State(initialValue: initial ?? .now)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            DatePicker("Due date", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Due Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave(date); dismiss()
                        }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Remove Due Date", role: .destructive) {
                            onSave(nil); dismiss()
                        }
                    }
                }
        }
    }
}
