import AppKit
import SwiftUI
import TortoiseCore

enum SidebarItem: String, CaseIterable, Identifiable {
    case play, addons, mods, patches, tweaks, display, settings, server, diagnostics, about

    var id: Self { self }

    var title: String {
        switch self {
        case .play: "Play"
        case .tweaks: "Tweaks"
        case .server: "Server"
        case .addons: "Addons"
        case .mods: "Mods"
        case .patches: "Patches"
        case .display: "Display"
        case .settings: "Settings"
        case .diagnostics: "Diagnostics"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .play: "play.fill"
        case .tweaks: "slider.horizontal.3"
        case .server: "server.rack"
        case .addons: "puzzlepiece.extension.fill"
        case .mods: "wrench.and.screwdriver.fill"
        case .patches: "square.and.arrow.down.fill"
        case .display: "display"
        case .settings: "gearshape.fill"
        case .diagnostics: "stethoscope"
        case .about: "info.circle.fill"
        }
    }
}

struct ContentView: View {
    @Environment(LauncherModel.self) private var model
    // TORTOISE_SECTION=server opens on another section (for snapshots).
    @State private var selection: SidebarItem = ProcessInfo.processInfo.environment["TORTOISE_SECTION"]
        .flatMap(SidebarItem.init(rawValue:)) ?? .play
    @State private var windowSize = CGSize.zero

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(selection: $selection)
                .padding([.top, .leading, .bottom], 10)
            Group {
                switch selection {
                case .play: PlayView(selection: $selection)
                case .tweaks: TweaksView()
                case .server: ServerView()
                case .addons: AddonsView()
                case .mods: ModsView()
                case .patches: PatchesView()
                case .display: DisplayView()
                case .settings: SettingsView()
                case .diagnostics: DiagnosticsView()
                case .about: AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Everything reaches the window's top edge; views keep clear of the title bar themselves.
        .ignoresSafeArea(.container, edges: .top)
        .coordinateSpace(.named(Theme.windowSpace))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
        .environment(\.windowSize, windowSize)
        .background { NebulaBackground(dimmed: selection != .play) }
        .foregroundStyle(Theme.text, Theme.textDim)
        .tint(Theme.accentMid)
        .buttonStyle(.glass)
        .focusEffectDisabled() // the buttons draw their own focus ring, in the theme's colours
        .preferredColorScheme(.dark)
        .task { await model.start() }
    }
}

/// The glass column on the left: the crest, the sections, the build.
private struct Sidebar: View {
    @Environment(LauncherModel.self) private var model
    @Binding var selection: SidebarItem
    @State private var height: CGFloat = 0

    /// A short window gets a smaller crest and tighter rows, so the footer stays in view.
    private var compact: Bool { height > 0 && height < 705 }

    var body: some View {
        VStack(spacing: 0) {
            brand
            VStack(spacing: compact ? 3 : 5) {
                ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                    Button { selection = item } label: {
                        Label(item == .addons && !model.addonUpdates.isEmpty ? "Addons (\(model.addonUpdates.count))" : item.title, systemImage: item.systemImage)
                    }
                    .buttonStyle(SidebarRowStyle(isSelected: item == selection, height: compact ? 32 : 39))
                    .keyboardShortcut(KeyEquivalent(Character(String((index + 1) % 10))), modifiers: .command)
                    .accessibilityAddTraits(item == selection ? .isSelected : [])
                }
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 10)
            footer
        }
        .frame(width: 214)
        .frame(maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .glassPanel(cornerRadius: 20, tint: 0.55)
    }

    private var brand: some View {
        VStack(spacing: 6) {
            Image(nsImage: Art.image("emblem.png") ?? NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: compact ? 55 : 82, height: compact ? 55 : 82)
                .shadow(color: Theme.glow.opacity(0.45), radius: 14)
            Text("Tortoise")
                .font(Theme.display(compact ? 23 : 27))
                .foregroundStyle(Theme.heading)
                .paintedLettering()
        }
        .padding(.top, 34) // the window buttons sit above
        .padding(.bottom, compact ? 10 : 16)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .gesture(WindowDragGesture())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tortoise")
    }

    private var footer: some View {
        VStack(spacing: 6) {
            OrnamentDivider().frame(width: 120)
            Text(buildSummary)
            Text("FEX runtime")
        }
        .font(Theme.display(12))
        .foregroundStyle(Theme.textDim)
        .padding(.bottom, 16)
    }

    private var buildSummary: String {
        guard let report = model.inspection else { return "No client" }
        if let ver = report.buildStringAt0x437C04, let build = report.buildNumberAt0x437BFC {
            return "Build \(ver) (\(build))"
        }
        if let fileVersion = report.exeInfo.fileVersion {
            return "Build \(fileVersion)"
        }
        return "Client ready"
    }
}

/// A section in the sidebar: a pink symbol and lettering; the chosen one a glowing magenta pill.
private struct SidebarRowStyle: ButtonStyle {
    let isSelected: Bool
    var height: CGFloat = 40

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, isSelected: isSelected, height: height)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        let isSelected: Bool
        let height: CGFloat
        @Environment(\.isFocused) private var isFocused
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            configuration.label
                .labelStyle(RowLabel(isSelected: isSelected, hovering: hovering))
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .background {
                    if isSelected {
                        shape.fill(LinearGradient(
                            colors: [Theme.actionBright.opacity(0.62), Theme.actionDark.opacity(0.45)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)))
                        .overlay(shape.strokeBorder(LinearGradient(
                            colors: [Color(hex: 0xFFD8F5), Theme.accent.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ), lineWidth: 1))
                        .shadow(color: Theme.glow.opacity(0.5), radius: 10)
                    } else if hovering {
                        shape.fill(Color.white.opacity(0.07))
                            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    }
                }
                .overlay {
                    if isFocused {
                        shape.inset(by: -2).stroke(Theme.accentBright.opacity(0.9), lineWidth: 2)
                    }
                }
                .opacity(configuration.isPressed ? 0.85 : 1)
                .contentShape(shape)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
    }

    private struct RowLabel: LabelStyle {
        let isSelected: Bool
        let hovering: Bool

        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 14) {
                configuration.icon
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white : Theme.accent)
                    .frame(width: 24)
                configuration.title
                    .font(Theme.display(16))
                    .foregroundStyle(isSelected || hovering ? Color.white : Theme.text.opacity(0.9))
            }
        }
    }
}

extension Int64 {
    var byteString: String { formatted(.byteCount(style: .file)) }
}
