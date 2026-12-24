import SwiftUI
import TortoiseCore

/// Non-binary alternatives to OctoMac's Tweaks pane.
struct TweaksView: View {
    @Environment(LauncherModel.self) private var model
    @State private var message: String?
    private let keys = [
        ("gxVSync", "Vertical sync", "Synchronize frames to the display refresh."),
        ("gxTripleBuffer", "Triple buffering", "Request an extra frame buffer for vertical sync."),
        ("hardwareCursor", "Hardware cursor", "Ask the game to use the hardware cursor."),
        ("cameraSmoothStyle", "Camera follow", "Follow your character when moving."),
        ("showGameTips", "Loading screen tips", "Show tips while loading zones.")
    ]
    @State private var values: [String: String] = [:]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageHeader("Tweaks")
            Form {
                Section {
                    Toggle("Clear WDB before Play", isOn: $model.clearWDBBeforeLaunch)
                    Toggle("Metal performance HUD", isOn: $model.metalHUD)
                } header: { PanelTitle("Launch") }
                if let folder = model.clientFolder {
                    Section {
                        ForEach(keys, id: \.0) { item in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.1).font(Theme.display(15)).foregroundStyle(Theme.heading)
                                    Text(item.2).foregroundStyle(Theme.textDim).font(.caption)
                                }
                                Spacer()
                                Picker(item.1, selection: Binding(
                                    get: { values[item.0] ?? "" },
                                    set: { value in
                                        guard !value.isEmpty else { return }
                                        do {
                                            try ClientTweak.apply(item.0, value: value, in: folder)
                                            values[item.0] = value
                                            message = "Saved for the next launch."
                                        } catch { message = error.localizedDescription }
                                    })) {
                                    Text("Game default").tag("").disabled(true)
                                    Text("Off").tag("0")
                                    Text("On").tag("1")
                                }.labelsHidden().frame(width: 150)
                            }
                        }
                        if let message { Text(message).textSelection(.enabled) }
                    } header: { PanelTitle("Game settings") } footer: {
                        Text("Changes are saved to WTF/Config.wtf after backing up the original. The game may ignore unsupported settings. WoW.exe stays unchanged.")
                    }
                    .task(id: folder) {
                        values = [:]
                        for item in keys { values[item.0] = ConfigWtf.value(of: item.0, in: folder) }
                    }
                } else { Text("Choose a game folder on Play to edit client settings.") }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .disabled(model.activity != .idle || model.gameIsRunning)
        }.navigationTitle("Tweaks")
    }
}
