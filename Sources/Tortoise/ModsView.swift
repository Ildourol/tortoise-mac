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
        ReferenceMod(id: "nampower", name: "nampower", summary: "Spell-queue and cast latency improvements for 1.12.1 clients."),
        ReferenceMod(id: "unitxp-sp3", name: "UnitXP SP3", summary: "Extended combat, camera, and targeting helpers via DLL injection."),
        ReferenceMod(id: "vanillahelpers", name: "VanillaHelpers", summary: "Memory and texture-limit helpers (incompatible with FEX)."),
        ReferenceMod(id: "classicapi", name: "ClassicAPI", summary: "Backported Lua API shims for modern addon compatibility."),
        ReferenceMod(id: "lexara", name: "Lexara", summary: "Optional gameplay/UI hook DLL (requires 1.1.0+ under FEX)."),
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
                        Text("Choose your Turtle WoW folder in Settings first.")
                    }
                } else {
                    Form {
                        Section {
                            Label(
                                "All unverified DLL mods remain OFF by default for clean Turtle WoW 1.18.1-7272",
                                systemImage: "shield.checkered"
                            )
                            .foregroundStyle(Theme.accentBright)
                            if model.runtime == .fex {
                                Label(
                                    "Under FEX (Settings), winerosetta.dll is not needed because FEX translates x87 and SSE instructions directly.",
                                    systemImage: "info.circle.fill"
                                )
                                .foregroundStyle(.secondary)
                            }
                        }

                        if let report = model.inspection {
                            Section {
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

                            Picker("D9VK (d3d9.dll)", selection: $model.d9vkPolicy) {
                                Text("None — MTLd3D").tag(D9VKPolicy.none)
                                Text("Use existing pinned D9VK").tag(D9VKPolicy.useExistingIfPinned)
                                Text("Deploy pinned D9VK from kit").tag(D9VKPolicy.deployFromKit)
                            }

                            Picker("winerosetta.dll", selection: $model.wineRosettaPolicy) {
                                Text("None — leave client untouched").tag(WineRosettaPolicy.none)
                                Text("Deploy winerosetta.dll to mods/").tag(WineRosettaPolicy.deployToMods)
                            }
                            .disabled(model.runtime == .fex)
                        } header: {
                            PanelTitle("Opt-In Runtime Support")
                        } footer: {
                            Text("All options default to leaving your client folder untouched. Deploying D9VK or winerosetta.dll uses SHA-256-verified binaries from Tortoise's runtime kit and backs up any replaced d3d9.dll.")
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
                                    Text("Unverified on Turtle 1.18.1 — Off by default")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.warning)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Theme.warning.opacity(0.14), in: .capsule)
                                }
                                .padding(.vertical, 2)
                            }
                        } header: {
                            PanelTitle("Optional Third-Party 1.12.1 DLL Mods")
                        } footer: {
                            Text("Informational reference only. Tortoise does not auto-download or inject unverified DLLs into Turtle WoW 1.18.1-7272.")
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
