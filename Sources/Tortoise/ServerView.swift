import AppKit
import SwiftUI
import TortoiseCore

struct ServerView: View {
    @Environment(LauncherModel.self) private var model
    @State private var editingProfile: ServerProfile?
    @State private var confirmApply = false
    @State private var confirmRestore = false
    @State private var showingAddSheet = false

    private var isMutatingBusy: Bool {
        model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader("Server") {
                Button("Add Server…") {
                    showingAddSheet = true
                }
                .buttonStyle(.glassProminent)
            }

            Form {
                savedServersSection
                realmlistAuditSection
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Server")
        .confirmationDialog("Apply the selected server to both realm files?", isPresented: $confirmApply, titleVisibility: .visible) {
            Button("Apply and Keep Patchlists") { model.applySelectedServerRealmlist() }
            Button("Apply and Clear Patchlists", role: .destructive) { model.applySelectedServerRealmlist(clearPatchlists: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Originals are backed up once. Clearing patchlists may disable client updates. Only clear them if you recognize an unwanted override.") }
        .confirmationDialog("Restore the original realm and configuration files?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restore Originals", role: .destructive) { model.restoreOriginalRealmlist() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This replaces current settings with the first saved originals, including graphics settings.") }
        .sheet(isPresented: $showingAddSheet) {
            ServerEditorSheet(
                existing: nil,
                defaultClientDirectory: model.clientFolder
            ) { profile in
                try model.saveServer(profile)
            }
        }
        .sheet(item: $editingProfile) { profile in
            ServerEditorSheet(
                existing: profile,
                defaultClientDirectory: model.clientFolder
            ) { updated in
                try model.saveServer(updated)
            }
        }
    }

    // MARK: - Saved Servers

    private var savedServersSection: some View {
        Section {
            if model.servers.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("No server profiles configured yet.")
                        .foregroundStyle(Theme.textDim)
                    Text("Add your own Turtle WoW server hostname or LAN IP. Tortoise never ships with hardcoded server addresses.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Add Server…") { showingAddSheet = true }
                        .buttonStyle(.glassProminent)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(model.servers) { profile in
                    let isSelected = model.selectedServer?.id == profile.id
                    HStack(spacing: 12) {
                        Button {
                            model.selectedServerID = profile.id
                            Task { await model.refreshClientStatus() }
                        } label: {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18))
                                .foregroundStyle(isSelected ? Theme.good : Theme.textDim)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.activity != .idle)
                        .accessibilityLabel(isSelected ? "Selected server" : "Select \(profile.name)")

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(profile.name)
                                    .font(Theme.display(16))
                                    .foregroundStyle(.white)
                                if profile.allowInsecureLocalStatus {
                                    Text("HTTP LAN")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.warning.opacity(0.2), in: Capsule())
                                        .foregroundStyle(Theme.warning)
                                }
                            }
                            Text(profile.formattedAddress)
                                .font(.callout)
                                .foregroundStyle(Theme.accent)
                                .textSelection(.enabled)
                            if let endpoint = profile.statusEndpoint {
                                Text("Status: \(endpoint.absoluteString)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textDim)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }

                        Spacer()

                        Button("Edit") {
                            editingProfile = profile
                        }
                        .disabled(isMutatingBusy)
                        Button(role: .destructive) {
                            model.deleteServer(id: profile.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.glassIcon)
                        .disabled(isMutatingBusy)
                        .help("Delete server profile")
                        .accessibilityLabel("Delete \(profile.name)")
                    }
                    .padding(.vertical, 4)
                }
            }
        } header: {
            PanelTitle("Saved Servers")
        } footer: {
            Text("Profiles are stored locally in \(model.paths.serversFile.displayPath).")
        }
    }

    // MARK: - Realmlist & Config Audit

    private var realmlistAuditSection: some View {
        Section {
            if let folder = model.clientFolder {
                LabeledContent("Client Folder") {
                    Text(folder.displayPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                if let audit = model.realmlistAudit {
                    LabeledContent("realmlist.wtf") {
                        Text(audit.realmlistValue ?? "Not set")
                            .foregroundStyle(audit.realmlistValue == nil ? Theme.textDim : Theme.text)
                            .textSelection(.enabled)
                    }
                    LabeledContent("WTF/Config.wtf realmList") {
                        Text(audit.configRealmListValue ?? "Not set")
                            .foregroundStyle(audit.configRealmListValue == nil ? Theme.textDim : Theme.text)
                            .textSelection(.enabled)
                    }
                    LabeledContent("patchlist directives") {
                        Text(patchlistSummary(audit))
                            .foregroundStyle(audit.hasOctoOverride ? Theme.warning : Theme.text)
                    }
                    LabeledContent("OctoWoW override check") {
                        Text(audit.hasOctoOverride ? "Detected (blocked by policy)" : "Clean")
                            .foregroundStyle(audit.hasOctoOverride ? Theme.danger : Theme.good)
                    }
                    if let matches = audit.matchesProfile {
                        LabeledContent("Profile Match") {
                            Text(matches ? "Matches selected server" : "Differs from selected server")
                                .foregroundStyle(matches ? Theme.good : Theme.warning)
                        }
                    }
                } else {
                    Text("No audit data yet. Refresh client inspection or choose a valid client folder.")
                        .foregroundStyle(Theme.textDim)
                }

                HStack(spacing: 10) {
                    Spacer()
                    Button("Restore Originals") {
                        confirmRestore = true
                    }
                    .disabled(isMutatingBusy)
                    Button("Apply to Client") {
                        confirmApply = true
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(model.selectedServer == nil || isMutatingBusy)
                }
            } else {
                Text("Choose a client folder on the Play page to audit realmlist.wtf and WTF/Config.wtf.")
                    .foregroundStyle(Theme.textDim)
            }
        } header: {
            PanelTitle("Realmlist & Config Audit")
        } footer: {
            Text("Turtle WoW 1.18.1 stores realmList in both realmlist.wtf and WTF/Config.wtf. Applying a profile backs up your original files first.")
        }
    }

    private func hasPatchlists(_ audit: RealmlistManager.AuditReport) -> Bool {
        !audit.patchlistDirectives.isEmpty || !(audit.configPatchlistValue?.isEmpty ?? true)
    }

    private func patchlistSummary(_ audit: RealmlistManager.AuditReport) -> String {
        var items = audit.patchlistDirectives
        if let cfg = audit.configPatchlistValue, !cfg.isEmpty {
            items.append("Config.wtf: \(cfg)")
        }
        return items.isEmpty ? "None (clean)" : items.joined(separator: ", ")
    }
}

// MARK: - Add / Edit Sheet

private struct ServerEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: ServerProfile?
    let defaultClientDirectory: URL?
    let onSave: (ServerProfile) throws -> Void

    @State private var name: String
    @State private var host: String
    @State private var authPortText: String
    @State private var clientDirectory: URL?
    @State private var statusEndpointText: String
    @State private var allowInsecureLocalStatus: Bool
    @State private var choosingFolder = false
    @State private var validationError: String?

    init(
        existing: ServerProfile?,
        defaultClientDirectory: URL?,
        onSave: @escaping (ServerProfile) throws -> Void
    ) {
        self.existing = existing
        self.defaultClientDirectory = defaultClientDirectory
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _host = State(initialValue: existing?.host ?? "")
        _authPortText = State(initialValue: existing?.authPort.map(String.init) ?? "")
        _clientDirectory = State(initialValue: existing?.clientDirectory ?? defaultClientDirectory)
        _statusEndpointText = State(initialValue: existing?.statusEndpoint?.absoluteString ?? "")
        _allowInsecureLocalStatus = State(initialValue: existing?.allowInsecureLocalStatus ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existing == nil ? "Add Server Profile" : "Edit Server Profile")
                .font(Theme.display(22))
                .foregroundStyle(Theme.heading)

            Form {
                TextField("Server Name", text: $name, prompt: Text("e.g. My Turtle Server"))
                TextField("Host / IP", text: $host, prompt: Text("play.example.com or 192.168.1.50"))
                TextField("Auth Port (optional)", text: $authPortText, prompt: Text("3724"))

                LabeledContent("Client Directory") {
                    HStack(spacing: 8) {
                        Text(clientDirectory?.displayPath ?? "Not chosen")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(clientDirectory == nil ? Theme.textDim : Theme.text)
                        Button("Choose…") { choosingFolder = true }
                    }
                }

                TextField("Status Endpoint (optional)", text: $statusEndpointText, prompt: Text("https://status.example.com"))
                Toggle("Allow Insecure Local Status (HTTP on LAN/localhost only)", isOn: $allowInsecureLocalStatus)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            if let validationError {
                Text(validationError)
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520, height: 430)
        .background(Theme.ink)
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                clientDirectory = url.standardizedFileURL
            }
        }
    }

    private func save() {
        validationError = nil

        let trimmedPort = authPortText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedPort: Int?
        if trimmedPort.isEmpty {
            parsedPort = nil
        } else if let port = Int(trimmedPort) {
            parsedPort = port
        } else {
            validationError = "Authentication port must be a valid number."
            return
        }

        let trimmedStatus = statusEndpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedStatusURL: URL?
        if trimmedStatus.isEmpty {
            parsedStatusURL = nil
        } else if let url = URL(string: trimmedStatus) {
            parsedStatusURL = url
        } else {
            validationError = "Status endpoint is not a valid URL."
            return
        }

        guard let targetDir = clientDirectory ?? defaultClientDirectory else {
            validationError = "Choose a client directory before saving this server profile."
            return
        }
        let profile = ServerProfile(
            id: existing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            host: host.trimmingCharacters(in: .whitespacesAndNewlines),
            authPort: parsedPort,
            clientDirectory: targetDir,
            statusEndpoint: parsedStatusURL,
            allowInsecureLocalStatus: allowInsecureLocalStatus,
            setPatchlist: existing?.setPatchlist ?? false
        )

        do {
            try onSave(profile)
            dismiss()
        } catch {
            validationError = error.localizedDescription
        }
    }
}
