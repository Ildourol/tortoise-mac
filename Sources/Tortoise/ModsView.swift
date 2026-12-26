import SwiftUI
import TortoiseCore

struct ModsView: View {
    @Environment(LauncherModel.self) private var model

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
                                statusRow("Next launch", value: model.useVanillaFixesIfPresent && report.hasVanillaFixes ? (ready(report) ? "VanillaFixes.exe" : "Blocked · review warnings") : "WoW.exe")
                                statusRow("VanillaFixes.exe", value: report.compatibility.loader.identity)
                                statusRow("VfPatcher.dll", value: report.compatibility.patcher.identity)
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

                        if let report = model.inspection {
                            SessionPanel(report: report)
                            LocalDLLs(report: report)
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

    private func ready(_ report: ClientInspectionReport) -> Bool {
        let session = ModSession(report)
        return report.compatibility.issues.isEmpty &&
            (!report.compatibility.experimentalHelper || model.helperTrial == report) &&
            (!model.history(in: report.root).requiresTrial(session) || model.modTrial == session)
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
        .task(id: model.inspection?.dllsTxtEntries) { await reload() }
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

private struct LocalDLLs: View {
    @Environment(LauncherModel.self) private var model
    let report: ClientInspectionReport
    @State private var pending: DLLCompatibility.Row?
    private var busy: Bool {
        model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy
    }

    var body: some View {
        Section {
            if report.compatibility.experimentalHelper && report.compatibility.issues.isEmpty &&
                report.buildStringAt0x437C04 == "1.18.1" && report.buildNumberAt0x437BFC == "7272" {
                Toggle("Test VanillaHelpers once · may crash under FEX", isOn: Binding(
                    get: { model.helperTrial == report },
                    set: { model.helperTrial = $0 ? report : nil }
                )).disabled(busy || !model.useVanillaFixesIfPresent)
            }
            ForEach(report.compatibility.rows) { row in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.path).foregroundStyle(Theme.accent).textSelection(.enabled)
                        Text((row.listed ? "Listed" : "Inactive") + " · " + row.identity)
                            .foregroundStyle(Theme.text)
                        if let hash = row.sha256 {
                            Text(hash).font(.caption.monospaced()).textSelection(.enabled)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if row.listed || (row.problem == nil && row.id != "vfpatcher" &&
                        (row.id != "vanillahelpers" || row.version != nil)) {
                        Button(row.listed ? "Disable" : "Enable") { pending = row }.disabled(busy)
                    }
                }
            }
        } header: {
            PanelTitle("Local DLLs")
        } footer: {
            Text("Listed means configured in dlls.txt. File identity cannot confirm successful loading or gameplay. Changes save a backup in .tortoise/backups/mods.")
        }
        .confirmationDialog("Change dlls.txt?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { row in
            Button(row.listed ? "Disable" : "Enable") { Task { await change(row) } }
            Button("Cancel", role: .cancel) {}
        } message: { row in
            Text("\(row.path) · \(report.root.displayPath)\nOnly enable files you trust. DLLs can run with your permissions.")
        }
    }

    private func change(_ row: DLLCompatibility.Row) async {
        guard !busy, model.clientFolder?.standardizedFileURL == report.root else { return }
        model.activity = .preparing("Updating dlls.txt…")
        model.helperTrial = nil
        let snapshot = report
        do {
            try await Task.detached { try snapshot.compatibility.toggle(row, in: snapshot.root) }.value
        } catch { model.errorMessage = error.localizedDescription }
        model.activity = .idle
        await model.refreshClientStatus()
    }
}

private struct SessionPanel: View {
    @Environment(LauncherModel.self) private var model
    let report: ClientInspectionReport
    @State private var dependencies: [String] = []

    var body: some View {
        let session = ModSession(report)
        let history = model.history(in: report.root)
        Section {
            Text(history.summary(for: session)).textSelection(.enabled)
            if let working = history.working.first, working != session {
                Text("Since last working setup · " + session.changes(from: working).joined(separator: ", "))
                    .foregroundStyle(Theme.warning)
            }
            ForEach(dependencies, id: \.self) { Text($0).foregroundStyle(Theme.warning) }
            if history.requiresTrial(session) && report.compatibility.issues.isEmpty {
                Toggle("Allow one test launch of this configuration", isOn: Binding(
                    get: { model.modTrial == session },
                    set: { model.modTrial = $0 ? session : nil }
                ))
            }
            HStack {
                Button("Rescan files") {
                    model.modTrial = nil
                    model.helperTrial = nil
                    Task { await model.refreshClientStatus() }
                }
                if history.last == session && history.outcome == .exited {
                    Button("Mark as working") { model.recordMods(session, in: report.root, result: .confirmed) }
                }
            }
        } header: {
            PanelTitle("VanillaFixes sessions")
        } footer: {
            Text("Mark a setup as working after testing in-game and exiting normally. This Mac remembers up to ten combinations of WoW.exe and listed DLLs. Changes require a test launch after you save a working setup.")
        }
        .disabled(model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy)
        .task(id: session.files.map { $0.path + ($0.digest ?? "") }) {
            let folder = report.root
            let scan = report.compatibility
            let wine = GameLauncher(paths: model.paths, runtime: model.runtime).wineDirectory
            dependencies = await Task.detached { scan.dependencyNotes(in: folder, wine: wine) }.value
        }
    }
}
