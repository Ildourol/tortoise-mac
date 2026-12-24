import AppKit
import SwiftUI
import TortoiseCore
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LauncherModel.self) private var model
    @State private var confirmUninstall = false
    @State private var maintenance: LauncherModel.Maintenance?
    @State private var checkingUpdate = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader("Settings")
            Form {
                Section {
                    LabeledContent("Client folder") {
                        Text(model.clientFolder?.displayPath ?? "Not selected")
                            .foregroundStyle(model.clientFolder == nil ? Theme.textDim : Theme.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    HStack(spacing: 8) {
                        Button("Choose Folder…") { pickClientFolder() }
                        if let folder = model.clientFolder {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([folder])
                            }
                            Button("Register In Place") {
                                Task { await model.importInPlace() }
                            }
                            Button("Copy Client…") { pickCopyDestination() }
                            Button("Verify Integrity") {
                                Task { await model.verifyClientIntegrity() }
                            }
                        }
                        Button("Install from ZIP…") { pickZipAndDestination() }
                    }
                    .disabled(model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy)
                } header: {
                    PanelTitle("Client Installation")
                } footer: {
                    Text("Tortoise uses your own clean Turtle WoW 1.18.1 client and never downloads game files from OctoWoW. Register In Place leaves original files untouched; Copy Client supports external SSDs.")
                }

                Section {
                    Text("FEX · Apple Silicon · macOS 26.5 or later")
                    Text(model.wineFexInstalled ? "Runtime installed" : "Play downloads and verifies the 199 MB runtime automatically.")
                    LabeledContent("Graphics", value: model.graphicsDevice)
                    if !model.hostCapabilities.fexSupported || !model.hostCapabilities.isAppleSilicon {
                        Text("Play requires macOS 26.5 or later on Apple Silicon. Use v0.1.1 on earlier supported systems.").foregroundStyle(.orange)
                    }
                    Group {
                        Button("Repair Runtime") { Task { await model.maintain(.repair) } }
                            .disabled(!model.hostCapabilities.fexSupported)
                        Button("Reset Wine Environment…") { maintenance = .reset }
                        Button("Remove FEX Runtime…", role: .destructive) { maintenance = .remove }
                    }
                    .disabled(model.activity != .idle || model.gameIsRunning)
                    Toggle("Clear WDB cache before launch", isOn: $model.clearWDBBeforeLaunch)
                    Toggle("Use VanillaFixes.exe if present", isOn: $model.useVanillaFixesIfPresent)
                } header: {
                    PanelTitle("Runtime Selection")
                } footer: {
                    Text("FEX translates x86 and x87 instructions directly.")
                }

                Section {
                    LabeledContent("Version", value: LauncherIdentity.version)
                    TextField("GitHub release feed URL (optional)", text: $model.releaseFeedURLString)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Check for launcher updates automatically", isOn: $model.checkLauncherUpdates)
                        .disabled(model.releaseFeedURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    HStack(spacing: 8) {
                        Button(checkingUpdate ? "Checking…" : "Check Now") {
                            checkingUpdate = true
                            Task {
                                await model.checkForLauncherUpdate()
                                checkingUpdate = false
                            }
                        }
                        .disabled(checkingUpdate)
                        if let release = model.availableRelease {
                            Link("Open Release \(release.tag)", destination: release.pageURL)
                        }
                    }
                    Text(model.updateCheckStatus)
                        .font(.caption)
                        .foregroundStyle(Theme.textDim)
                } header: {
                    PanelTitle("Launcher Updates")
                } footer: {
                    Text("Launcher self-updates are completely separate from game client files and addons. Leave the feed URL blank to keep updates disabled.")
                }

                Section {
                    Button("Remove Launcher Data…", role: .destructive) {
                        confirmUninstall = true
                    }
                    .disabled(model.gameIsRunning || model.activity != .idle || model.addonBusy || model.patchBusy)
                } header: {
                    PanelTitle("Uninstall")
                } footer: {
                    Text("Removes Tortoise's runtime, Wine prefix, caches, and .tortoise metadata. Your game client folder is always preserved.")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Settings")
        .alert(maintenance?.rawValue ?? "Maintenance", isPresented: Binding(
            get: { maintenance != nil }, set: { if !$0 { maintenance = nil } }
        ), presenting: maintenance) { action in
            Button("Move to Trash", role: .destructive) { Task { await model.maintain(action) } }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action == .reset
                 ? "Move the Wine environment and its settings to Trash. Your separate client and runtime stay in place."
                 : "Move the FEX runtime to Trash. The next Play downloads about 199 MB. Your client and Wine settings stay in place.")
        }
        .confirmationDialog(
            "Remove Tortoise launcher data?",
            isPresented: $confirmUninstall,
            titleVisibility: .visible
        ) {
            Button("Remove Data (Keep Server Profiles)", role: .destructive) {
                Task { await model.uninstallLauncherData(keepServers: true) }
            }
            Button("Remove All Launcher Data", role: .destructive) {
                Task { await model.uninstallLauncherData(keepServers: false) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your game client folder and original realmlist backup will remain safe. Only Tortoise's own runtime and metadata will be removed.")
        }
    }

    private func pickClientFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Client"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await model.chooseClientFolder(url) }
        }
    }

    private func pickCopyDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Copy Here"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await model.copyClient(to: url) }
        }
    }

    private func pickZipAndDestination() {
        let zipPanel = NSOpenPanel()
        zipPanel.allowedContentTypes = [.zip]
        zipPanel.canChooseFiles = true
        zipPanel.canChooseDirectories = false
        zipPanel.prompt = "Select ZIP"
        guard zipPanel.runModal() == .OK, let zipURL = zipPanel.url else { return }

        let dstPanel = NSOpenPanel()
        dstPanel.canChooseDirectories = true
        dstPanel.canChooseFiles = false
        dstPanel.canCreateDirectories = true
        dstPanel.prompt = "Install Here"
        guard dstPanel.runModal() == .OK, let dstURL = dstPanel.url else { return }

        Task { await model.installFromZip(archive: zipURL, destination: dstURL) }
    }
}
