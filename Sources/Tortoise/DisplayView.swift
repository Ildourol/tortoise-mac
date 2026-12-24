import SwiftUI
import TortoiseCore

struct DisplayView: View {
    @Environment(LauncherModel.self) private var model
    private static let hasBattery = PowerSource.hasBattery

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader("Display")
            Form {
                Section {
                    Picker("Renderer", selection: $model.renderer) {
                        Text("Automatic").tag(Renderer.automatic)
                        Text("DXVK (D9VK over MoltenVK)").tag(Renderer.dxvk)
                        Text("MTLd3D (Metal)").tag(Renderer.mtld3d)
                    }
                    .disabled(model.runtime == .fex)
                    Picker("Colors", selection: $model.displayOptions.colors) {
                        Text("Accurate, like retail").tag(DisplayOptions.Colors.accurate)
                        Text("Vivid").tag(DisplayOptions.Colors.vivid)
                    }
                } header: {
                    PanelTitle("Graphics")
                } footer: {
                    Text((model.runtime == .fex
                        ? "The experimental FEX runtime (Settings) always draws with MTLd3D."
                        : "Automatic uses DXVK when a pinned D9VK d3d9.dll is present or deployed, otherwise MTLd3D.")
                        + " Colors apply to MTLd3D: Accurate converts sRGB colors for your display; Vivid sends them as-is.")
                }

                Section {
                    Picker("Frame rate limit", selection: $model.displayOptions.frameRateLimit) {
                        Text("None").tag(0)
                        ForEach([30, 40, 60, 90, 120], id: \.self) { Text("\($0) fps").tag($0) }
                    }
                    if Self.hasBattery {
                        Toggle("Only on battery", isOn: $model.displayOptions.limitOnBatteryOnly)
                            .disabled(model.displayOptions.frameRateLimit == 0)
                    }
                    Toggle("Metal performance HUD", isOn: $model.metalHUD)
                    Picker("HUD position", selection: $model.displayOptions.hudPosition) {
                        Text("Top left").tag(DisplayOptions.HUDPosition.topLeft)
                        Text("Top center").tag(DisplayOptions.HUDPosition.topCenter)
                        Text("Top right, over the minimap").tag(DisplayOptions.HUDPosition.topRight)
                        Text("Center left").tag(DisplayOptions.HUDPosition.centerLeft)
                        Text("Center").tag(DisplayOptions.HUDPosition.center)
                        Text("Center right").tag(DisplayOptions.HUDPosition.centerRight)
                        Text("Bottom left").tag(DisplayOptions.HUDPosition.bottomLeft)
                        Text("Bottom center").tag(DisplayOptions.HUDPosition.bottomCenter)
                        Text("Bottom right").tag(DisplayOptions.HUDPosition.bottomRight)
                    }
                    .disabled(!model.metalHUD)
                } header: {
                    PanelTitle("Performance")
                } footer: {
                    Text("A frame rate limit helps reduce heat, fan noise, and battery drain"
                        + (Self.hasBattery ? "; Only on battery applies the cap when launching unplugged." : ".")
                        + " The Metal HUD shows FPS and GPU frame time over the game.")
                }

                Section {
                    Picker("Window", selection: $model.displayOptions.windowMode) {
                        Text("Full screen").tag(DisplayOptions.WindowMode.fullscreen)
                        Text("Window").tag(DisplayOptions.WindowMode.windowed)
                        Text("Maximized window").tag(DisplayOptions.WindowMode.maximized)
                        Text("As set in the game").tag(DisplayOptions.WindowMode.game)
                    }
                    Picker("Resolution", selection: $model.displayOptions.resolution) {
                        Text(matchLabel).tag(DisplayOptions.Resolution.matchDisplay)
                        Text("As set in the game").tag(DisplayOptions.Resolution.game)
                    }
                    Picker("Retina", selection: $model.displayOptions.retina) {
                        Text("Automatic").tag(DisplayOptions.Retina.automatic)
                        Text("On").tag(DisplayOptions.Retina.on)
                        Text("Off").tag(DisplayOptions.Retina.off)
                    }
                    LabeledContent("Main display", value: displayDescription)
                } header: {
                    PanelTitle("Screen")
                } footer: {
                    Text("Applied each time you press Play; original WTF/Config.wtf is backed up before any change. Retina renders at native pixel resolution.")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Display")
    }

    private var matchLabel: String {
        guard let display = model.mainDisplay else { return "Match the display" }
        return "Match the display (\(model.displayOptions.matchedResolution(for: display).replacingOccurrences(of: "x", with: " × ")))"
    }

    private var displayDescription: String {
        guard let display = model.mainDisplay else { return "Unknown" }
        let size = "\(display.pixelWidth) × \(display.pixelHeight)"
        return display.isRetina ? "\(size), Retina (\(display.pointWidth) × \(display.pointHeight) points)" : "\(size), not Retina"
    }
}
