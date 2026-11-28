import MulticaKit
import SwiftUI

/// An agent's profile, with Message to start a new chat with it.
struct AgentDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var chat: ChatSession?
    @State private var isStarting = false
    @State private var errorMessage: String?
    let agent: Agent

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Avatar(name: agent.name, path: agent.avatarURL, isAgent: true, size: 72)
                    Text(agent.name).font(.title2.bold())
                    if let availability = agent.runtimeAvailability {
                        HStack(spacing: 6) {
                            AvailabilityDot(availability: availability)
                            Text(availability.capitalized).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        startChat()
                    } label: {
                        if isStarting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Label("Message", systemImage: "bubble.left.fill").frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isStarting || agent.isArchived)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if !agent.description.isEmpty {
                Section("About") {
                    Text(agent.description)
                }
            }
        }
        .navigationTitle(agent.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $chat) { ChatConversationView(chat: $0) }
        .errorAlert($errorMessage)
    }

    private func startChat() {
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                chat = try await session.chats.startSession(agentID: agent.id)
            } catch {
                errorMessage = error.userMessage
            }
        }
    }
}
