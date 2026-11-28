import MulticaKit
import SwiftUI
import UniformTypeIdentifiers

/// Installed plugins, and for admins what has been published into the
/// workspace: publish a bundle, review a version's scopes, install it, and
/// configure it with a form generated from its manifest.
struct PluginsSettingsView: View {
    let canEdit: Bool

    @Environment(WorkspaceSession.self) private var session
    @State private var store: PluginsStore?
    @State private var uninstalling: PluginInstallation?
    @State private var deletingPackage: PluginPackage?
    @State private var importing = false

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Plugins")
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button("Publish a Plugin", systemImage: "square.and.arrow.up") { importing = true }
                        .disabled(store?.isMutating ?? true)
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip]) { result in
            guard let store, case .success(let url) = result else { return }
            Task { await publish(url, store: store) }
        }
        .task {
            if store == nil { store = PluginsStore(api: session.api, workspaceID: session.workspace.id, canManage: canEdit) }
            await store?.refresh()
        }
    }

    private func content(_ store: PluginsStore) -> some View {
        LoadingContent(state: store.installed, retry: store.refresh) { _ in
            List {
                if !canEdit { ReadOnlyNotice() }
                Section {
                    ForEach(store.plugins) { plugin in
                        NavigationLink {
                            PluginDetailView(pluginID: plugin.id, store: store, canEdit: canEdit)
                        } label: {
                            PluginRow(plugin: plugin)
                        }
                        .swipeActions {
                            if canEdit { Button("Uninstall", role: .destructive) { uninstalling = plugin } }
                        }
                    }
                    if store.plugins.isEmpty {
                        Text("No plugins are installed.").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Installed")
                }
                if canEdit {
                    published(store)
                }
            }
        }
        .refreshable { await store.refresh() }
        .sheet(item: Binding(get: { store.preview }, set: { if $0 == nil { store.dismissPreview() } })) { preview in
            PluginConsentSheet(preview: preview, store: store)
        }
        .confirmationDialog(
            "Uninstall \(uninstalling?.name ?? "")?",
            isPresented: Binding(get: { uninstalling != nil }, set: { if !$0 { uninstalling = nil } }),
            titleVisibility: .visible, presenting: uninstalling
        ) { plugin in
            Button("Uninstall", role: .destructive) { Task { await store.uninstall(plugin) } }
        } message: { _ in
            Text("Its settings, secrets and schedules are removed. The published versions stay, so it can be installed again.")
        }
        .confirmationDialog(
            "Delete \(deletingPackage?.name ?? "")?",
            isPresented: Binding(get: { deletingPackage != nil }, set: { if !$0 { deletingPackage = nil } }),
            titleVisibility: .visible, presenting: deletingPackage
        ) { package in
            Button("Delete Every Version", role: .destructive) { Task { await store.deletePackage(package) } }
        } message: { _ in
            Text("Its published versions are removed from this workspace.")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    @ViewBuilder
    private func published(_ store: PluginsStore) -> some View {
        if store.packages.isEmpty {
            Section {
                Button("Publish a Plugin", systemImage: "square.and.arrow.up") { importing = true }
            } header: {
                Text("Published to This Workspace")
            } footer: {
                Text("Nothing has been published here yet. A plugin is a .zip holding multica.plugin.json and every file it names.")
            }
        }
        ForEach(store.packages) { package in
            Section {
                ForEach(package.versions) { version in
                    PackageVersionRow(version: version, upgrade: package.installedVersion != nil, busy: store.isMutating) {
                        Task { await store.review(versionID: version.id) }
                    }
                }
            } header: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(package.name)
                        Text(package.pluginKey).font(.caption.monospaced()).textCase(nil)
                    }
                    Spacer()
                    Menu {
                        Button("Delete Every Version", systemImage: "trash", role: .destructive) { deletingPackage = package }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More for \(package.name)")
                }
            }
        }
    }

    private func publish(_ url: URL, store: PluginsStore) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            await store.publish(data, filename: url.lastPathComponent)
        } catch {
            store.reportError(error)
        }
    }
}

private struct PluginRow: View {
    let plugin: PluginInstallation

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(plugin.name).font(.headline)
                Text(plugin.version).font(.caption.monospaced()).foregroundStyle(.secondary)
                if !plugin.enabled {
                    Text("Disabled").font(.caption).foregroundStyle(.orange)
                }
            }
            if let description = plugin.description, !description.isEmpty {
                Text(description).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Text(plugin.pluginKey).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PackageVersionRow: View {
    let version: PluginPackageVersion
    let upgrade: Bool
    let busy: Bool
    let review: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(version.version).font(.body.monospaced())
                HStack(spacing: 6) {
                    if let date = version.publishedAt { Text(date, format: .dateTime.year().month().day()) }
                    Text(version.digest.prefix(12)).font(.caption.monospaced())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if version.installed {
                Text("In Use").font(.caption.weight(.medium)).foregroundStyle(.green)
            } else {
                Button(upgrade ? "Review Upgrade" : "Review & Install", action: review)
                    .buttonStyle(.bordered)
                    .disabled(busy)
            }
        }
    }
}

/// The consent screen: the raw scopes with a plain line each, and what will
/// run on a schedule. Installing grants exactly what is shown.
private struct PluginConsentSheet: View {
    let preview: PluginPreview
    let store: PluginsStore

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(preview.manifest.name).font(.title3.weight(.semibold))
                        Text(byline).font(.subheadline).foregroundStyle(.secondary)
                        if let description = preview.manifest.description, !description.isEmpty {
                            Text(description).padding(.top, 4)
                        }
                    }
                }
                Section {
                    if preview.scopes.isEmpty {
                        Text("Nothing beyond running its own code.").foregroundStyle(.secondary)
                    }
                    ForEach(preview.scopes, id: \.self) { scope in
                        ScopeRow(scope: scope, isNew: preview.addedScopes.contains(scope))
                    }
                } header: {
                    Text("This Plugin Requests")
                } footer: {
                    Text("Approval applies to this version only, within these scopes and each person's own permissions.")
                }
                if !preview.scheduledHooks.isEmpty {
                    Section {
                        ForEach(preview.scheduledHooks) { hook in
                            ScheduleRow(hook: hook)
                        }
                    } header: {
                        Text("Runs Automatically")
                    } footer: {
                        Text("Installing enables these schedules. If several runs are missed, only the latest is delivered.")
                    }
                }
            }
            .navigationTitle(preview.installed ? "Upgrade Plugin" : "Install Plugin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if store.isMutating {
                        ProgressView()
                    } else {
                        Button(preview.installed ? "Grant & Upgrade" : "Grant & Install") {
                            Task { await store.confirmInstall() }
                        }
                    }
                }
            }
            .interactiveDismissDisabled(store.isMutating)
        }
    }

    private var byline: String {
        var parts: [String] = []
        if !preview.manifest.authorName.isEmpty { parts.append(String(localized: "by \(preview.manifest.authorName)")) }
        parts.append(String(localized: "version \(preview.version)"))
        if preview.installed, let from = preview.installedVersion { parts.append(String(localized: "upgrading from \(from)")) }
        return parts.joined(separator: " · ")
    }
}

struct ScopeRow: View {
    let scope: String
    var isNew = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(PluginScope.description(scope))
                    .foregroundStyle(PluginScope.isKnown(scope) ? Color.primary : Color.red)
                Text(scope).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            if isNew {
                Spacer()
                Text("New").font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
        }
    }
}

struct ScheduleRow: View {
    let hook: PluginHook

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hook.name)
            if let schedule = hook.schedule {
                Text("\(schedule.frequency) · \(schedule.timezone)").font(.caption).foregroundStyle(.secondary)
                Text(schedule.cron).font(.caption.monospaced()).foregroundStyle(.secondary)
                if let next = schedule.nextRunAt {
                    Text("Next: \(next.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
