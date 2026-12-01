import MulticaKit
import SwiftUI

/// Personal API tokens for the CLI and scripts: create (shown once), list, revoke.
struct TokensSettingsView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: SettingsListStore<PersonalAccessToken>?
    @State private var showCreate = false
    @State private var created: PersonalAccessToken?
    @State private var revoking: PersonalAccessToken?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("API Tokens")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Token", systemImage: "plus") { showCreate = true }
            }
        }
        .task {
            if store == nil {
                let api = session.api
                store = SettingsListStore(order: { $0.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) } }) {
                    try await api.personalAccessTokens()
                }
            }
            await store?.refresh()
        }
        .sheet(isPresented: $showCreate) {
            NewTokenSheet { name, days in
                guard let store else { return false }
                let api = session.api
                guard let token = await store.upsert({ try await api.createPersonalAccessToken(name: name, expiresInDays: days) }) else {
                    return false
                }
                created = token
                return true
            }
        }
        .sheet(item: $created) { token in
            TokenRevealSheet(token: token)
        }
    }

    private func content(_ store: SettingsListStore<PersonalAccessToken>) -> some View {
        LoadingContent(state: store.state, retry: store.refresh) { _ in
            List {
                Section {
                    ForEach(store.items) { token in
                        TokenRow(token: token)
                            .swipeActions {
                                Button("Revoke", role: .destructive) { revoking = token }
                            }
                            .contextMenu {
                                Button("Revoke", systemImage: "trash", role: .destructive) { revoking = token }
                            }
                    }
                } footer: {
                    Text("Tokens act as you in every workspace. Use one with `multica login --token`.")
                }
            }
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView(
                        "No tokens", systemImage: "key",
                        description: Text("Create a token to use the Multica CLI or API from scripts."))
                }
            }
        }
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Revoke \(revoking?.name ?? "")?", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
            titleVisibility: .visible, presenting: revoking
        ) { token in
            Button("Revoke Token", role: .destructive) {
                let api = session.api
                Task { await store.remove(token.id) { try await api.revokePersonalAccessToken(id: token.id) } }
            }
        } message: { _ in
            Text("Anything using this token stops working.")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

private struct TokenRow: View {
    let token: PersonalAccessToken

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(token.name).font(.body.weight(.medium))
                if token.isExpired() {
                    Text("Expired").font(.caption).foregroundStyle(.red)
                }
            }
            Text("\(token.tokenPrefix)…").font(.caption.monospaced()).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if let created = token.createdAt {
                    Text("Created \(created.formatted(date: .abbreviated, time: .omitted))")
                }
                if let used = token.lastUsedAt {
                    Text("Used \(used.relative)")
                } else {
                    Text("Never used")
                }
                if let expires = token.expiresAt, !token.isExpired() {
                    Text("Expires \(expires.formatted(date: .abbreviated, time: .omitted))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct NewTokenSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCreate: (String, Int?) async -> Bool
    @State private var name = ""
    @State private var expiry: Int? = PersonalAccessToken.defaultExpiryDays
    @State private var isSaving = false

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, e.g. Laptop CLI", text: $name, prompt: desktopPrompt(Text("Name, e.g. Laptop CLI"))).promptField()
                Picker("Expires", selection: $expiry) {
                    ForEach(PersonalAccessToken.expiryOptions, id: \.self) { days in
                        if let days {
                            Text("In \(days) days").tag(Optional(days))
                        } else {
                            Text("Never").tag(Int?.none)
                        }
                    }
                }
            }
            .desktopForm()
            .navigationTitle("New Token")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        isSaving = true
                        Task {
                            if await onCreate(trimmed, expiry) { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(trimmed.isEmpty || isSaving)
                }
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium])
    }
}

/// The plaintext token, once. Done stays off until the person says they stored it.
private struct TokenRevealSheet: View {
    @Environment(\.dismiss) private var dismiss
    let token: PersonalAccessToken
    @State private var stored = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(token.token ?? "").font(.body.monospaced()).textSelection(.enabled)
                    CopyButton(text: token.token ?? "", title: "Copy Token")
                    CopyButton(text: "multica login --token \(token.token ?? "")", title: "Copy Login Command")
                } footer: {
                    Text("This is the only time the token is shown. Store it somewhere safe.")
                }
                Section {
                    Toggle("I've stored the token", isOn: $stored)
                }
            }
            .desktopForm()
            .navigationTitle(token.name)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(!stored)
                }
            }
        }
        .macSheetFrame()
        .interactiveDismissDisabled(!stored)
    }
}
