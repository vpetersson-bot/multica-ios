import Foundation
import Observation

/// One project page: the project, its progress, activity, resources,
/// members and the signed-in member's subscription.
@MainActor
@Observable
public final class ProjectDetailStore {
    public private(set) var project: LoadState<Project>
    public private(set) var progress: ProjectProgressDetail?
    public private(set) var activity: [ProjectActivityEntry] = []
    public private(set) var activityLoaded = false
    public private(set) var hasMoreActivity = false
    public private(set) var isLoadingMoreActivity = false
    public private(set) var resources: [ProjectResource] = []
    /// A private project's member list; empty for workspace projects.
    public private(set) var members: [ProjectMember] = []
    public private(set) var managerID: String?
    public private(set) var isSubscribed = false
    /// Set once the project is deleted, here or elsewhere.
    public private(set) var isDeleted = false
    public private(set) var mutationError: String?

    public let projectID: String
    private let api: APIClient
    private let activityPageSize: Int
    private let insightsRefreshDelay: Duration
    private var activityCursor: String?
    private var insightsRefreshRunning = false
    private var insightsRefreshPending = false
    private let onProjectChanged: @MainActor (Project) -> Void

    /// - Parameters:
    ///   - initial: what the list already knows, shown until the fetch lands.
    ///   - insightsRefreshDelay: issue events arrive in bursts; progress and
    ///     activity refresh once per burst, after this delay.
    public init(
        api: APIClient, projectID: String, initial: Project? = nil, activityPageSize: Int = 30,
        insightsRefreshDelay: Duration = .seconds(1), onProjectChanged: @escaping @MainActor (Project) -> Void = { _ in }
    ) {
        self.api = api
        self.projectID = projectID
        self.project = initial.map { .loaded($0) } ?? .idle
        self.activityPageSize = activityPageSize
        self.insightsRefreshDelay = insightsRefreshDelay
        self.onProjectChanged = onProjectChanged
    }

    // MARK: Loading

    public func refresh() async {
        if project.value == nil { project = .loading }
        do {
            let loaded = try await api.project(id: projectID)
            setProject(loaded)
        } catch is CancellationError {
            return
        } catch {
            if project.value == nil { project = .failed(error.userMessage) }
            return
        }
        async let insights: Void = refreshInsights()
        async let resources: Void = refreshResources()
        async let members: Void = refreshMembers()
        async let subscription = try? api.projectSubscription(id: projectID)
        _ = await (insights, resources, members)
        if let subscribed = await subscription { isSubscribed = subscribed }
    }

    /// Progress and the first page of activity.
    public func refreshInsights() async {
        async let progress = try? api.projectProgress(id: projectID)
        async let page = try? api.projectActivity(id: projectID, limit: activityPageSize)
        if let value = await progress { self.progress = value }
        if let value = await page {
            activity = value.entries
            activityCursor = value.nextCursor
            hasMoreActivity = value.nextCursor != nil
            activityLoaded = true
        }
    }

    public func loadMoreActivity() async {
        guard let cursor = activityCursor, !isLoadingMoreActivity else { return }
        isLoadingMoreActivity = true
        defer { isLoadingMoreActivity = false }
        do {
            let page = try await api.projectActivity(id: projectID, before: cursor, limit: activityPageSize)
            let known = Set(activity.map(\.id))
            activity += page.entries.filter { !known.contains($0.id) }
            activityCursor = page.nextCursor
            hasMoreActivity = page.nextCursor != nil
        } catch is CancellationError {
        } catch {
            mutationError = error.userMessage
        }
    }

    public func refreshResources() async {
        if let value = try? await api.projectResources(id: projectID) {
            resources = value.sorted { $0.position < $1.position }
        }
    }

    /// Only a private project has a member list worth reading.
    public func refreshMembers() async {
        guard project.value?.visibility == .private else {
            members = []
            managerID = nil
            return
        }
        if let value = try? await api.projectMembers(id: projectID) {
            members = value.members
            managerID = value.managerID
        }
    }

    // MARK: Edits

    /// Saves a change and shows the server's answer. Returns false on failure.
    @discardableResult
    public func update(_ request: UpdateProjectRequest) async -> Bool {
        guard !request.isEmpty else { return true }
        do {
            let updated = try await api.updateProject(id: projectID, request)
            setProject(updated)
            if request.visibility != nil || request.memberIDs != nil || request.lead.isChange { await refreshMembers() }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Adds and removes members of an already-private project one call at a time, as the web does.
    @discardableResult
    public func setMembers(_ userIDs: Set<String>) async -> Bool {
        let current = Set(members.map(\.userID))
        let added = userIDs.subtracting(current)
        let removed = current.subtracting(userIDs)
        do {
            if !added.isEmpty { try await api.addProjectMembers(id: projectID, userIDs: added.sorted()) }
            for userID in removed.sorted() { try await api.removeProjectMember(id: projectID, userID: userID) }
            await refreshMembers()
            return true
        } catch {
            mutationError = error.userMessage
            await refreshMembers()
            return false
        }
    }

    /// Returns how many autopilots the archive paused, or nil on failure.
    @discardableResult
    public func archive() async -> Int? {
        do {
            let response = try await api.archiveProject(id: projectID)
            setProject(response.project)
            return response.pausedAutopilotIDs.count
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    @discardableResult
    public func restore() async -> Bool {
        do {
            setProject(try await api.restoreProject(id: projectID))
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    @discardableResult
    public func delete() async -> Bool {
        do {
            try await api.deleteProject(id: projectID)
            isDeleted = true
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Flips the subscription at once and reverts if the server refuses.
    public func setSubscribed(_ subscribed: Bool) async {
        let previous = isSubscribed
        isSubscribed = subscribed
        do {
            isSubscribed = try await api.setProjectSubscription(id: projectID, subscribed: subscribed)
        } catch {
            isSubscribed = previous
            mutationError = error.userMessage
        }
    }

    @discardableResult
    public func addResource(_ request: CreateProjectResourceRequest) async -> Bool {
        do {
            let created = try await api.createProjectResource(projectID: projectID, request)
            if !resources.contains(where: { $0.id == created.id }) { resources.append(created) }
            await refreshResources()
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Removes the row at once and puts it back if the server refuses.
    public func removeResource(_ resource: ProjectResource) async {
        let previous = resources
        resources.removeAll { $0.id == resource.id }
        do {
            try await api.deleteProjectResource(projectID: projectID, resourceID: resource.id)
        } catch {
            resources = previous
            mutationError = error.userMessage
        }
    }

    /// Shows a newer copy of the project that another store got from the
    /// server, such as after a workflow switch.
    public func adopt(_ value: Project) {
        guard value.id == projectID else { return }
        setProject(value)
    }

    public func clearError() { mutationError = nil }

    // MARK: Realtime

    /// Project events replace or remove the project; issue events refresh
    /// progress and activity once per burst.
    public func apply(_ event: RealtimeEvent) async {
        switch event.type {
        case "project:updated", "project:created":
            if let updated = event.decodePayload(Project.self, at: "project") {
                guard updated.id == projectID else { return }
                let visibilityChanged = updated.visibility != project.value?.visibility
                setProject(updated)
                if visibilityChanged { await refreshMembers() }
            } else {
                await refresh()
            }
        case "project:deleted":
            if event.payload?["project_id"]?.stringValue == projectID { isDeleted = true }
        case "issue:created", "issue:updated":
            let issue = event.decodePayload(Issue.self, at: "issue")
            let moved = event.payload?["project_changed"] == .bool(true)
            if issue == nil || issue?.projectID == projectID || moved { await scheduleInsightsRefresh() }
        case "issue:deleted", "issue_labels:changed", "label:updated", "label:deleted":
            await scheduleInsightsRefresh()
        default:
            break
        }
    }

    /// Coalesces a burst of events into one refresh after the delay; events
    /// arriving while it runs schedule exactly one more.
    func scheduleInsightsRefresh() async {
        if insightsRefreshRunning {
            insightsRefreshPending = true
            return
        }
        insightsRefreshRunning = true
        defer { insightsRefreshRunning = false }
        repeat {
            insightsRefreshPending = false
            if insightsRefreshDelay > .zero { try? await Task.sleep(for: insightsRefreshDelay) }
            await refreshInsights()
        } while insightsRefreshPending
    }

    private func setProject(_ value: Project) {
        project = .loaded(value)
        onProjectChanged(value)
    }
}

extension FieldUpdate {
    /// Whether the update sets or clears the field.
    public var isChange: Bool {
        if case .unchanged = self { return false }
        return true
    }
}
