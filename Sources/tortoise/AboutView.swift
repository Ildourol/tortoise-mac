import AppKit
import SwiftUI
import TortoiseCore

struct AboutView: View {
    var body: some View {
        VStack(spacing: 0) {
            PageHeader("About")
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        Image(nsImage: Art.image("emblem.png") ?? NSApp.applicationIconImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 96, height: 96)
                            .shadow(color: Theme.glow.opacity(0.45), radius: 16)
                        Text(LauncherIdentity.appName)
                            .font(Theme.display(32))
                            .foregroundStyle(Theme.heading)
                            .paintedLettering()
                        Text("Version \(LauncherIdentity.version)")
                            .font(Theme.display(14))
                            .foregroundStyle(Theme.textDim)
                        Text("Standalone Apple Silicon macOS launcher for user-supplied Turtle WoW 1.18.1 clients.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.text)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 460)
                    }
                    .padding(.vertical, 12)

                    OrnamentDivider().frame(width: 240)

                    VStack(alignment: .leading, spacing: 10) {
                        PanelTitle("License & Attribution")
                        Text("Released under the MIT License.")
                            .font(.subheadline)
                        Text("Copyright (c) 2026 noinstances\nCopyright (c) 2026 Project Contributors")
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.textDim)
                        RowRule()
                        Text("Credits")
                            .font(.headline)
                        Group {
                            creditRow("OctoMac", "MIT — Upstream launcher foundation & dark-glass layout")
                            creditRow("WoWSilicon", "GPL-3.0 — Wine runtime, kit & Apple Silicon research")
                            creditRow("Wine", "LGPL-2.1-or-later — Windows compatibility layer")
                            creditRow("MoltenVK", "Apache-2.0 — Vulkan over Metal")
                            creditRow("MTLd3D & D9VK", "zlib — Direct3D 9 translation backends")
                            creditRow("winerosetta & x87sidecar", "MIT — Rosetta 2 instruction & x87 acceleration")
                            creditRow("FEX", "MIT — Experimental arm64 x86 emulation")
                            creditRow("Cinzel Typeface", "SIL OFL 1.1 — Display typography")
                            creditRow("swift-argument-parser", "Apache-2.0 — CLI executable only")
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 560, alignment: .leading)
                    .glassPanel(cornerRadius: 16, tint: 0.45)

                    Text("No proprietary World of Warcraft or Turtle WoW game files are included or distributed. Always supply your own legally acquired client.")
                        .font(.caption)
                        .foregroundStyle(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 500)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("About")
    }

    private func creditRow(_ name: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 150, alignment: .leading)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.textDim)
        }
    }
}
