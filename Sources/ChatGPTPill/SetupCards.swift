import SwiftUI

struct SystemPromptCard: View {
    @ObservedObject var model: PillModel
    private let slot: Personality
    @State private var draft: String

    init(model: PillModel) {
        self.model = model
        let slot = model.personality
        self.slot = slot
        _draft = State(initialValue: model.systemPrompt(for: slot))
    }

    var body: some View {
        MetalCard {
            VStack(spacing: 9) {
                Text("System Prompt").font(.inter(20, bold: true))
                Text(model.name(for: slot)).font(.inter(12)).foregroundStyle(.secondary)
                TextEditor(text: $draft)
                    .font(.inter(14))
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .background { Recess(shape: RoundedRectangle(cornerRadius: 12), tint: .black.opacity(0.50)) }
                    .accessibilityLabel("System prompt for \(model.name(for: slot))")
                HStack {
                    Button("Reset to Default") { draft = slot.defaultPrompt }
                    Spacer()
                    Button("Cancel") { model.dismiss() }
                    Button("Save") { model.saveSystemPrompt(draft, for: slot) }
                        .keyboardShortcut(.defaultAction)
                }
                .buttonStyle(SetupButton())
            }
            .padding(PillMetrics.responseBodyInset)
        }
    }
}

struct ConnectionSettingsCard: View {
    @ObservedObject var model: PillModel
    @ObservedObject var connection: OpenAIConnection
    @State private var apiKey = ""
    @State private var adminKey = ""
    @State private var project: String

    init(model: PillModel) {
        self.model = model
        connection = model.connection
        _project = State(initialValue: model.connection.billingProject)
    }

    var body: some View {
        MetalCard {
            VStack(spacing: 9) {
                Text("Settings").font(.inter(20, bold: true))
                Picker("OpenAI connection", selection: $connection.mode) {
                    ForEach(ConnectionMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        if connection.mode == .subscription { subscription }
                        else { api }
                        if let status = connection.status {
                            Text(status).font(.inter(12)).foregroundStyle(Color.orange.opacity(0.93))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .background { Recess(shape: RoundedRectangle(cornerRadius: 12), tint: .black.opacity(0.50)) }
                HStack {
                    Spacer()
                    Button("Done") { model.dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
            .buttonStyle(SetupButton())
            .padding(PillMetrics.responseBodyInset)
        }
        .alert("You’re using your ChatGPT plan", isPresented: $connection.showPlanConfirmation) {
            Button("Got it", role: .cancel) {}
        } message: {
            Text("Eligible ChatGPT requests use the allowance or credits you authorized. Review limits in ChatGPT Settings → Usage.")
        }
    }

    @ViewBuilder private var subscription: some View {
        if !connection.accounts.isEmpty {
            Picker("ChatGPT account", selection: $connection.activeAccountID) {
                Text("Choose an account").tag(nil as String?)
                ForEach(connection.accounts) { account in
                    Text(account.label).tag(Optional(account.id))
                }
            }
            .disabled(connection.authorizing)
        }
        if connection.authorizing {
            HStack {
                ProgressView().controlSize(.small)
                Text("Connecting to ChatGPT…").font(.inter(13))
                Spacer()
                Button("Cancel") { connection.cancelSignIn() }
            }
        } else {
            HStack {
                if connection.activeAccount?.tokens == nil {
                    Button("Continue with ChatGPT") { connection.signIn(account: connection.activeAccount) }
                } else {
                    Button("Reconnect") { connection.signIn(account: connection.activeAccount) }
                    Button("Sign Out") { connection.signOut() }
                }
                if !connection.accounts.isEmpty {
                    Button("Add Account") { connection.signIn() }
                }
            }
            Text("Approve plan usage in your browser. ChatGPT checks this account for GPT‑6 Luna before sending.")
                .font(.inter(12))
                .foregroundStyle(.secondary)
        }
    }

    private var api: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SecureField(connection.hasAPIKey ? "API key saved in Keychain" : "OpenAI project API key", text: $apiKey)
                Button("Save Key") {
                    connection.saveAPIKey(apiKey)
                    apiKey = ""
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if connection.hasAPIKey { Button("Remove") { connection.saveAPIKey("") } }
            }
            Text("Exact weekly billing").font(.inter(12, bold: true))
            SecureField(connection.hasAdminKey ? "Admin key saved in Keychain" : "Organization admin key", text: $adminKey)
            HStack {
                TextField("OpenAI project ID", text: $project)
                Button("Save Billing") {
                    connection.saveBilling(adminKey: adminKey, project: project)
                    adminKey = ""
                }
                if connection.hasAdminKey { Button("Remove Admin Key") { connection.removeBillingKey() } }
            }
            Text("Billed costs come from the selected project. Chat requests use your project API key.")
                .font(.inter(12)).foregroundStyle(.secondary)
        }
    }
}

private struct SetupButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.inter(12, bold: true))
            .padding(.horizontal, 11)
            .frame(height: 25)
            .background { TintedGlass(shape: Capsule(), tint: .graphite.opacity(0.74)) }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
