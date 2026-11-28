import MulticaKit
import SwiftUI

/// Every private project with who is in it, for workspace owners. A private
/// project opens to its members only, so this is an owner's way in: join
/// one to be added to its member list (its members are told), then open it.
struct PrivateProjectsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: PrivateProjectsStore?
    @State private var joining: PrivateProjectOverview?
    @State private var opened: Project?

    private static let shownMembers = 8

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Private Projects")
        .task {
            if store == nil { store = PrivateProjectsStore(api: session.api) }
            await store?.refresh()
        }
        .navigationDestination(item: $opened) { ProjectDetailView(project: $0) }
        .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
        .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
    }

    private func content(_ store: PrivateProjectsStore) -> some View {
        LoadingContent(state: store.state, retry: store.refresh) { projects in
            List {
                Section {
                    ForEach(projects) { project in
                        row(project, store: store)
                    }
                } footer: {
                    Text(
                        "Only the members of a private project can open it. As a workspace owner you can see who is in each one, and add yourself when you need to step in."
                    )
                }
            }
            .overlay {
                if projects.isEmpty {
                    ContentUnavailableView(
                        "No private projects", systemImage: "lock",
                        description: Text("This workspace has no private projects."))
                }
            }
        }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .confirmationDialog(
            joining.map { String(localized: "Join “\($0.title)”?") } ?? "",
            isPresented: Binding(get: { joining != nil }, set: { if !$0 { joining = nil } }),
            titleVisibility: .visible, presenting: joining
        ) { project in
            Button("Join Project") { Task { await join(project, store: store) } }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text(
                project.members.isEmpty
                    ? "This project has no members. You will be its only member, and will see its issues, comments, and attachments."
                    : "You will be added to this project's member list and will see its issues, comments, and attachments. Its current members will be notified."
            )
        }
        .errorAlert(Binding(get: { store.lastError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func row(_ project: PrivateProjectOverview, store: PrivateProjectsStore) -> some View {
        HStack(spacing: 12) {
            Text(project.icon.flatMap { $0.isEmpty ? nil : $0 } ?? "📁")
                .font(.title3)
                .frame(width: 36, height: 36)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(project.title).font(.headline).lineLimit(1)
                    if project.archivedAt != nil { ArchivedTag() }
                }
                Text(memberNames(project)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if project.isMember {
                Button("Open") { open(project) }
                    .buttonStyle(.bordered)
                    .accessibilityHint("You're a member")
            } else if store.joiningID == project.id {
                ProgressView()
            } else {
                Button("Join") { joining = project }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.joiningID != nil)
                    .accessibilityIdentifier("private-project-join-\(project.id)")
            }
        }
        .padding(.vertical, 2)
    }

    private func memberNames(_ project: PrivateProjectOverview) -> String {
        guard !project.members.isEmpty else { return String(localized: "No members") }
        let ordered = project.membersLeadFirst
        var names = ordered.prefix(Self.shownMembers).map { member in
            project.isLead(member) ? String(localized: "\(member.name) (lead)") : member.name
        }
        let rest = ordered.count - names.count
        if rest > 0 { names.append(String(localized: "+\(rest) more")) }
        return names.joined(separator: ", ")
    }

    private func join(_ project: PrivateProjectOverview, store: PrivateProjectsStore) async {
        joining = nil
        guard let joined = await store.join(project) else { return }
        // The project is visible now; lists and pickers pick it up.
        await directory.refresh()
        opened = directory.project(id: joined.id) ?? joined
    }

    private func open(_ project: PrivateProjectOverview) {
        if let known = directory.project(id: project.id) {
            opened = known
        } else {
            Task {
                if let loaded = try? await session.api.project(id: project.id) { opened = loaded }
            }
        }
    }
}
