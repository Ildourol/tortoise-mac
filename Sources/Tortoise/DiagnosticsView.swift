import SwiftUI
import TortoiseCore

struct DiagnosticsView: View {
    @Environment(LauncherModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader("Diagnostics") {
                HStack(spacing: 8) {
                    Button("Refresh") {
                        Task {
                            await model.refreshClientStatus()
                            model.refreshDiagnostics()
                        }
                    }.disabled(model.activity != .idle)
                    Button("Show Launch Log") { model.showLaunchLog() }
                    Button(model.collectingLogs ? "Exporting…" : "Export Redacted Report…") {
                        model.exportRedactedDiagnostics()
                    }
                    .disabled(model.collectingLogs)
                }
            }
            Form {
                Section {
                    LabeledContent("GPU", value: model.graphicsDevice)
                    LabeledContent("Maximum display refresh", value: String(model.refreshHz) + " Hz")
                    Text(model.performanceSummary).textSelection(.enabled)
                    Toggle("Metal performance HUD", isOn: $model.metalHUD)
                } header: {
                    PanelTitle("Next launch")
                } footer: {
                    Text("The frame budget is a target. Enable the HUD before launching to see actual FPS and GPU frame time.")
                }
                if let report = model.inspection, !report.warnings.isEmpty {
                    Section {
                        ForEach(Array(report.warnings.enumerated()), id: \.offset) { _, warning in
                            Text(warning).textSelection(.enabled)
                        }
                    } header: { PanelTitle("Inspection warnings") }
                }
                if let diag = model.diagnostics {
                    Section {
                        LabeledContent("Apple Silicon (arm64)", value: diag.capabilities.isAppleSilicon ? "Yes" : "No")
                        LabeledContent("macOS Version", value: diag.capabilities.macOSVersion)
                        LabeledContent("FEX Supported (26.5+)", value: diag.capabilities.fexSupported ? "Yes" : "No (Experimental unavailable)")
                    } header: {
                        PanelTitle("Host Capabilities")
                    }

                    Section {
                        LabeledContent("Wine r18 (FEX, Experimental)", value: diag.wineFexInstalled ? (diag.fexPrefixReady ? "Installed · Prefix ready" : "Installed · Prefix not initialized") : "Not installed")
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
