import SwiftUI
import TortoiseCore

struct ModsView: View {
    @Environment(LauncherModel.self) private var model

    private struct ReferenceMod: Identifiable {
        let id: String
        let name: String
        let summary: String
    }

    private static let referenceMods: [ReferenceMod] = [
        ReferenceMod(id: "transmogfix", name: "transmogfix", summary: "Transmog helper. Filename alone cannot identify its publisher."),
        ReferenceMod(id: "unitxp_sp3", name: "UnitXP SP3", summary: "Extended combat, camera, and targeting helpers via DLL injection."),
        ReferenceMod(id: "vanillahelpers", name: "VanillaHelpers", summary: "Memory and texture-limit helpers (incompatible with FEX)."),
        ReferenceMod(id: "wow_turbo", name: "wow_turbo", summary: "Frame-pacing and client performance DLL mod."),
        ReferenceMod(id: "libsiliconpatch", name: "libSiliconPatch", summary: "Apple Silicon Wine compatibility patch DLL."),
    ]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader("Mods")
            Group {
                if model.clientFolder == nil {
                    ContentUnavailableView {
                        Label("No client folder", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text("Choose your Turtle WoW folder on Play first.")
                    }
                } else {
                    Form {
                        Section {
                            Label(
                                "Third-party DLLs require VanillaFixes. Check your server rules before enabling mods.",
                                systemImage: "shield.checkered"
                            )
                            .foregroundStyle(Theme.accentBright)
                            Label(
                                "FEX translates x87 and SSE instructions directly.",
                                systemImage: "info.circle.fill"
                            )
                            .foregroundStyle(.secondary)
                        }

                        if let folder = model.clientFolder { ManagedMods(folder: folder).id(folder) }
                        if let report = model.inspection {
                            Section {
                                statusRow("WoW.exe", value: report.executableBaseline)
                                statusRow("Next launch", value: model.useVanillaFixesIfPresent && report.hasVanillaFixes ? "VanillaFixes.exe" : "WoW.exe")
                                statusRow("VanillaFixes.exe", value: report.hasVanillaFixes ? "Present" : "Not present (clean Turtle WoW 1.18.1)")
                                statusRow("d3d9.dll", value: report.hasD3D9 ? "Present" : "Not present (builtin MTLd3D)")
                                statusRow(
                                    "dlls.txt",
                                    value: report.hasDllsTxt
                                        ? (report.dllsTxtEntries.isEmpty ? "Present (no active entries)" : report.dllsTxtEntries.joined(separator: ", "))
                                        : "Not present"
                                )
                                statusRow(
                                    "Companion files",
                                    value: report.companionFiles.isEmpty ? "None detected" : report.companionFiles.joined(separator: ", ")
                                )
                                ForEach(report.warnings, id: \.self) { warning in
                                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                                        .font(.caption)
                                        .foregroundStyle(Theme.warning)
                                }
                            } header: {
                                PanelTitle("Client DLL Status")
                            } footer: {
                                Text("Read-only inspection of your selected client folder. Tortoise never deletes or overwrites twdiscord.dll, twloader.dll, TurtleWoW.exe, or TWPatcher.exe.")
                            }
                        }

                        Section {
                            Toggle("Use VanillaFixes.exe if present", isOn: $model.useVanillaFixesIfPresent)
                                .toggleStyle(.switch)

                        } header: {
                            PanelTitle("Opt-In Runtime Support")
                        } footer: {
                            Text("DXVK is optional in Display settings.")
                        }

                        Section {
                            ForEach(Self.referenceMods) { mod in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(mod.name)
                                            .font(Theme.display(14, weight: 700))
                                            .foregroundStyle(Theme.accent)
                                        Text(mod.summary)
                                            .font(.callout)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 12)
                                    Text(model.inspection?.modStatus(mod.id) ?? "Awaiting inspection")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.warning)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Theme.warning.opacity(0.14), in: .capsule)
                                }
                                .padding(.vertical, 2)
                            }
                        } header: {
                            PanelTitle("Other client mods")
                        } footer: {
                            Text("Checks the game folder, mods folder and dlls.txt. Listed means configured, not confirmed loaded.")
                        }
                    }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .navigationTitle("Mods")
    }

    private func statusRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

private struct ManagedMods: View {
    @Environment(LauncherModel.self) private var model
    let folder: URL
    private struct Row: Identifiable {
        let mod: CommunityMod
        let state: CommunityMod.State
        let enabled: Bool
        let rollback: Bool
        var id: String { mod.id }
    }
    private enum Action: String { case install = "Install", update = "Update", enable = "Enable", disable = "Disable", restore = "Go back", remove = "Move to Trash" }
    private struct Request {
        let mod: CommunityMod
        let action: Action
    }
    @State private var rows: [Row] = []
    @State private var pending: Request?
    @State private var message: String?

    var body: some View {
        Section {
            if let message { Text(message).foregroundStyle(Theme.warning).textSelection(.enabled) }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(row.mod.name).font(Theme.display(16)).foregroundStyle(Theme.heading)
                        Link(row.mod.tag, destination: row.mod.page)
                        Spacer()
                        if row.enabled { Text("Listed in dlls.txt").foregroundStyle(Theme.good) }
                    }
                    Text(row.mod.summary).foregroundStyle(Theme.textDim)
                    HStack {
                        if row.enabled { action(.disable, row.mod) }
                        switch row.state {
                        case .missing:
                            if !row.enabled { action(.install, row.mod) } else { Text("File missing") }
                        case .protected: Text("Unrecognized copy preserved").foregroundStyle(Theme.warning)
                        case .previous:
                            Text("Previous release")
                            if !row.enabled { action(.update, row.mod) }
                        case .current:
                            if !row.enabled {
                                action(.enable, row.mod)
                                if row.rollback { action(.restore, row.mod) }
                                action(.remove, row.mod)
                            }
                        }
                    }
                    .disabled(model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy)
                }.padding(.vertical, 4)
            }
        } header: {
            PanelTitle("Optional mods")
        } footer: {
            Text("Install downloads the selected version from its author. Enable edits dlls.txt and saves a backup. Hashes verify file identity. Compatibility with your game and server is untested.")
        }
        .task { await reload() }
        .confirmationDialog("Confirm mod change", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { request in
            Button("\(request.action.rawValue) \(request.mod.name)") { Task { await run(request) } }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text("\(request.mod.filename) · \(folder.displayPath)\nThird-party code can run with your permissions when loaded. Only use mods you trust.")
        }
    }

    private func action(_ action: Action, _ mod: CommunityMod) -> some View {
        Button(action.rawValue) { pending = Request(mod: mod, action: action) }
    }

    private func reload() async {
        let root = folder
        do {
            rows = try await Task.detached {
                try CommunityMod.all.map { mod in
                    Row(mod: mod, state: mod.state(in: root), enabled: try mod.active(in: root), rollback: mod.canRestore(in: root))
                }
            }.value
        } catch { message = error.localizedDescription }
    }

    private func run(_ request: Request) async {
        guard model.clientFolder == folder, model.activity == .idle, !model.gameIsRunning, !model.addonBusy, !model.patchBusy else { return }
        let mod = request.mod
        model.activity = .preparing("\(request.action.rawValue) \(mod.name)…")
        message = nil
        do {
            switch request.action {
            case .install, .update: try await mod.install(in: folder)
            case .enable, .disable: try mod.setEnabled(request.action == .enable, in: folder)
            case .restore: try mod.restore(in: folder)
            case .remove:
                guard mod.state(in: folder) == .current, try !mod.active(in: folder) else { throw CommunityError.occupied }
                try SafeFS.moveToTrash(at: SafeFS.containedURL(for: mod.filename, in: folder))
            }
        } catch {
            message = error.localizedDescription
            model.errorMessage = message
        }
        await reload()
        model.activity = .idle
        await model.refreshClientStatus()
    }
}
