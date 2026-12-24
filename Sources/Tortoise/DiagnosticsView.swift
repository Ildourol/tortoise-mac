import SwiftUI
import TortoiseCore

struct DiagnosticsView: View {
    @Environment(LauncherModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            PageHeader("Diagnostics") {
                HStack(spacing: 8) {
                    Button("Refresh") { model.refreshDiagnostics() }
                    Button("Show Launch Log") { model.showLaunchLog() }
                    Button(model.collectingLogs ? "Exporting…" : "Export Redacted Report…") {
                        model.exportRedactedDiagnostics()
                    }
                    .disabled(model.collectingLogs)
                }
            }
            Form {
                if let diag = model.diagnostics {
                    Section {
                        LabeledContent("Apple Silicon (arm64)", value: diag.capabilities.isAppleSilicon ? "Yes" : "No")
                        LabeledContent("macOS Version", value: diag.capabilities.macOSVersion)
                        LabeledContent("Rosetta 2 Installed", value: diag.capabilities.rosettaInstalled ? "Yes" : "No")
                        LabeledContent("FEX Supported (26.5+)", value: diag.capabilities.fexSupported ? "Yes" : "No (Experimental unavailable)")
                    } header: {
                        PanelTitle("Host Capabilities")
                    }

                    Section {
                        LabeledContent("Wine r17 (Rosetta 2)", value: diag.wineRosettaInstalled ? (diag.rosettaPrefixReady ? "Installed · Prefix ready" : "Installed · Prefix not initialized") : "Not installed")
                        LabeledContent("Wine r18 (FEX, Experimental)", value: diag.wineFexInstalled ? (diag.fexPrefixReady ? "Installed · Prefix ready" : "Installed · Prefix not initialized") : "Not installed")
                        LabeledContent("Optional Kit Files", value: diag.installedKitFiles.isEmpty ? "None" : diag.installedKitFiles.joined(separator: ", "))
                    } header: {
                        PanelTitle("Runtime Status")
                    }

                    if let clientSummary = diag.clientSummary {
                        Section {
                            Text(clientSummary)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } header: {
                            PanelTitle("Client Summary")
                        }
                    }

                    Section {
                        if diag.redactedLogTail.isEmpty {
                            Text("No launch log recorded yet.")
                                .foregroundStyle(Theme.textDim)
                        } else {
                            ScrollView {
                                Text(diag.redactedLogTail)
                                    .font(.system(.caption2, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: 140, maxHeight: 280)
                        }
                    } header: {
                        PanelTitle("Recent Launch Log (Redacted)")
                    } footer: {
                        Text("Usernames, emails, IPv4 addresses, API tokens, and account/password entries are redacted automatically.")
                    }
                } else {
                    Section {
                        Text("Press Refresh to collect a zero-network local diagnostics snapshot.")
                            .foregroundStyle(Theme.textDim)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Diagnostics")
        .onAppear { model.refreshDiagnostics() }
    }
}
