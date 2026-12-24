import AppKit
import SwiftUI
import TortoiseCore
import UniformTypeIdentifiers

struct PatchesView: View {
    @Environment(LauncherModel.self) private var model
    @State private var picked: PickedFile?
    @State private var removing: ManagedPatch?

    struct PickedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private var hasCustomPatches: Bool {
        model.patches.contains { !$0.isBaseClientProtected }
    }

    private var isPatchActionBlocked: Bool {
        model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader("Patches") {
                Button("Add Patch File…") { pickPatchFile() }
                    .disabled(isPatchActionBlocked || model.clientFolder == nil)
            }
            Group {
                if model.clientFolder == nil {
                    ContentUnavailableView {
                        Label("No client folder", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text("Choose your Turtle WoW folder in Settings first.")
                    }
                } else {
                    form
                }
            }
            .frame(maxHeight: .infinity)
        }
        .navigationTitle("Patches")
        .task { model.reloadPatches() }
        .sheet(item: $picked) { file in
            ImportPatchSheet(sourceURL: file.url)
        }
        .confirmationDialog(
            "Remove \(removing?.filename ?? "patch")?",
            isPresented: Binding(
                get: { removing != nil },
                set: { if !$0 { removing = nil } }
            ),
            presenting: removing
        ) { patch in
            Button("Remove", role: .destructive) {
                model.removePatch(filename: patch.filename)
            }
        } message: { patch in
            Text("A backup of \(patch.filename) is saved before moving it to the Trash.")
        }
    }

    private var form: some View {
        Form {
            if model.patchError != nil || model.patchMessage != nil || !model.patchConflicts.isEmpty {
                Section {
                    if let error = model.patchError {
                        PatchBanner(
                            text: error,
                            systemImage: "exclamationmark.triangle.fill",
                            tint: Theme.warning
                        ) { model.patchError = nil }
                    }
                    if let message = model.patchMessage {
                        PatchBanner(
                            text: message,
                            systemImage: "info.circle.fill",
                            tint: Theme.accent
                        ) { model.patchMessage = nil }
                    }
                    ForEach(model.patchConflicts) { conflict in
                        Label(conflict.message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.warning)
                    }
                }
            }

            Section {
                if model.patches.isEmpty {
                    Text("No MPQ files found in Data/. Zero optional custom patches ship by default.")
                        .foregroundStyle(.secondary)
                } else {
                    if !hasCustomPatches {
                        Text("Zero optional custom patches ship by default. Base-client archives remain protected and read-only.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.patches) { patch in
                        PatchRow(patch: patch, removing: $removing)
                    }
                }
            } header: {
                PanelTitle("Data Folder")
            } footer: {
                Text("Custom patches must use safe patch-<slug>.mpq names. Disabling renames a managed patch to .disabled. Base-client MPQs are protected and cannot be toggled or removed.")
            }

            Section {
                if model.patchBackups.isEmpty {
                    Text("No patch backups yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.patchBackups) { backup in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(backup.filename)
                                    .font(Theme.display(14, weight: 700))
                                    .foregroundStyle(Theme.accent)
                                Text("\(backup.size.byteString) · \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Restore") {
                                model.rollbackPatch(backupID: backup.id)
                            }
                            .disabled(isPatchActionBlocked)
                        }
                    }
                }
            } header: {
                PanelTitle("Backups & Rollback")
            } footer: {
                Text("Backups are stored inside .tortoise/backups/patches/ and SHA-256 verified before restoring.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private func pickPatchFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "mpq") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        picked = PickedFile(url: url)
    }
}

private struct PatchRow: View {
    @Environment(LauncherModel.self) private var model
    let patch: ManagedPatch
    @Binding var removing: ManagedPatch?

    private var isPatchActionBlocked: Bool {
        model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(patch.record?.displayName ?? patch.filename)
                        .font(Theme.display(14, weight: 700))
                        .foregroundStyle(patch.isEnabled ? Theme.accent : Theme.textDim)
                    badge
                }
                Text("\(patch.diskFilename) · \(patch.size.byteString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let desc = patch.record?.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if patch.isSymlink {
                    Label("Symlink detected — blocked for safety", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
            Spacer()
            if !patch.isBaseClientProtected && patch.record != nil && !patch.isSymlink {
                Toggle("Enabled", isOn: Binding(
                    get: { patch.isEnabled },
                    set: { model.setPatchEnabled($0, filename: patch.filename) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(isPatchActionBlocked)
                Button {
                    removing = patch
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove \(patch.filename)")
                .disabled(isPatchActionBlocked)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var badge: some View {
        if patch.isBaseClientProtected {
            Text("Base (Protected)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.good)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Theme.good.opacity(0.14), in: .capsule)
        } else if patch.record != nil {
            Text("Managed")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.accentBright)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Theme.action.opacity(0.45), in: .capsule)
        } else {
            Text("Unmanaged")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.textDim)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.1), in: .capsule)
        }
    }
}

private struct ImportPatchSheet: View {
    @Environment(LauncherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let sourceURL: URL
    @State private var filename = ""
    @State private var title = ""
    @State private var description = ""
    @State private var version = "1.0.0"

    private var isValidFilename: Bool {
        (try? PatchManager.validatePatchFilename(filename.trimmingCharacters(in: .whitespacesAndNewlines))) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import \(sourceURL.lastPathComponent)")
                .font(Theme.display(19, weight: 800))
                .foregroundStyle(Theme.heading)
            Form {
                TextField("Patch filename", text: $filename, prompt: Text("patch-custom.mpq"))
                TextField("Title", text: $title, prompt: Text("Optional display name"))
                TextField("Description", text: $description, prompt: Text("Optional description"))
                TextField("Version", text: $version, prompt: Text("1.0.0"))
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            if !filename.isEmpty && !isValidFilename {
                Text("Filename must match patch-<slug>.mpq with safe ASCII characters (letters, numbers, -, _).")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Import") {
                    let trimmedName = filename.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.importPatch(
                        from: sourceURL,
                        filename: trimmedName,
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                        version: version.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!isValidFilename || model.activity != .idle || model.gameIsRunning || model.addonBusy || model.patchBusy)
            }
        }
        .buttonStyle(.glass)
        .padding(20)
        .frame(width: 480)
        .background { NebulaBackground(dimmed: true) }
        .onAppear {
            let raw = sourceURL.lastPathComponent
            if (try? PatchManager.validatePatchFilename(raw)) != nil {
                filename = raw
            } else {
                let stem = sourceURL.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: " ", with: "-")
                    .filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
                let cleanStem = stem.lowercased().hasPrefix("patch-") ? String(stem.dropFirst(6)) : stem
                filename = cleanStem.isEmpty ? "patch-custom.mpq" : "patch-\(cleanStem).mpq"
            }
        }
    }
}

private struct PatchBanner: View {
    let text: String
    let systemImage: String
    let tint: Color
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(text)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textDim)
            .help("Dismiss")
        }
        .font(.callout)
        .padding(10)
        .glassPanel(cornerRadius: 12)
    }
}
