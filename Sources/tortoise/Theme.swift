import AppKit
import CoreImage
import CoreText
import Observation
import SwiftUI
import TortoiseCore

/// The launcher's look, "Nebula Vista": the whole window is a painting of a pink-violet nebula over a
/// fantasy sea, with frosted plum glass on top, cream-gold lettering and a glowing magenta Play button.
/// The artwork is the app's own (Resources/Art). Display text is set in Friz Quadrata when the player's
/// client provides it (see `GameFonts`), otherwise in Cinzel (bundled, SIL Open Font License).
enum Theme {
    // MARK: Colors

    /// Behind everything, and the veil over the painting on pages other than Play.
    static let ink = Color(hex: 0x14071F)
    /// Frosted glass: the tint over the blur.
    static let glassTint = Color(hex: 0x3D1557)
    static let glassTintDeep = Color(hex: 0x220A33)
    /// Icons, links and highlights.
    static let accent = Color(hex: 0xFF9BE3)
    static let accentBright = Color(hex: 0xFFE0F6)
    static let accentMid = Color(hex: 0xD86BE8)
    static let accentDeep = Color(hex: 0x7A2C9E)
    /// Body text and secondary text.
    static let text = Color(hex: 0xFFF5FC)
    static let textDim = Color(hex: 0xDCC0E6)
    /// The Play button and the chosen section: hot pink into violet.
    static let action = Color(hex: 0xC22FD6)
    static let actionBright = Color(hex: 0xFF45C8)
    static let actionDark = Color(hex: 0x6A24D8)
    static let glow = Color(hex: 0xFF5AD6)
    /// Good news, warnings and errors.
    static let good = Color(hex: 0x5EE6B4)
    static let warning = Color(hex: 0xFFC15E)
    static let danger = Color(hex: 0xFF6B8B)

    /// Title lettering: cream gold warming to rose.
    static let heading = LinearGradient(
        colors: [Color(hex: 0xFFF6E3), Color(hex: 0xFFD9A6), Color(hex: 0xE9A2C4)],
        startPoint: .top,
        endPoint: .bottom
    )
    /// Glass edges, bright where the light catches them.
    static let trim = LinearGradient(
        colors: [Color.white.opacity(0.55), Color(hex: 0xFF9BE3, opacity: 0.4), Color.white.opacity(0.08)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    /// Lines between rows.
    static let rule = Color.white.opacity(0.16)
    /// The dark edge under lettering set on the painting.
    static let letterShadow = Color(hex: 0x2A0638, opacity: 0.85)
    /// The window's coordinate space, which frosted glass lines its backdrop up with.
    static let windowSpace = "window"

    // MARK: Fonts

    /// The display face at `size`: Friz Quadrata (one weight; `weight` applies to Cinzel and the
    /// system serif only).
    @MainActor
    static func display(_ size: CGFloat, weight: CGFloat = 700) -> Font {
        FontBook.shared.font(size: size, weight: weight)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// The display typeface. Observable, so text redraws in Friz Quadrata once the font arrives (the
/// first time, after the launcher has looked into the client folder).
@MainActor
@Observable
final class FontBook {
    static let shared = FontBook()

    /// Changes when a font is added.
    private(set) var revision = 0
    @ObservationIgnored private(set) var hasGameFont = false
    @ObservationIgnored private let hasCinzel: Bool
    @ObservationIgnored private var cache: [Key: Font] = [:]

    private struct Key: Hashable {
        let size: CGFloat
        let weight: CGFloat
    }

    private static let frizFamily = "Friz Quadrata TT"

    private init() {
        hasCinzel = Bundle.main.url(forResource: "Cinzel", withExtension: "ttf", subdirectory: "Fonts")
            .map { Self.register($0) && Self.isAvailable("Cinzel") } ?? false
        // A copy taken from the client before: in the launcher's own folder, so reading it is quick.
        if let friz = GameFonts.cachedFrizQuadrata(paths: LauncherPaths()),
           Self.register(friz),
           Self.isAvailable(Self.frizFamily) {
            hasGameFont = true
        }
    }

    /// Uses Friz Quadrata from `url` from now on.
    func addGameFont(at url: URL) {
        guard !hasGameFont, Self.register(url), Self.isAvailable(Self.frizFamily) else { return }
        hasGameFont = true
        cache = [:]
        revision += 1
    }

    func font(size: CGFloat, weight: CGFloat) -> Font {
        _ = revision // redraw when a font arrives
        let key = Key(size: size, weight: weight)
        if let font = cache[key] { return font }
        let font: Font
        if hasGameFont {
            font = Font(Self.font(family: Self.frizFamily, size: size))
        } else if hasCinzel {
            let wght = NSNumber(value: 0x7767_6874) // the 'wght' axis
            font = Font(Self.font(family: "Cinzel", size: size, variation: [wght: NSNumber(value: Double(weight))]))
        } else {
            font = .system(size: size, weight: weight >= 800 ? .heavy : weight >= 600 ? .bold : .semibold, design: .serif)
        }
        cache[key] = font
        return font
    }

    private static func register(_ url: URL) -> Bool {
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return true }
        // Registered already (e.g. a second window): fine.
        return (error?.takeRetainedValue()).map { CFErrorGetCode($0) == CTFontManagerError.alreadyRegistered.rawValue } ?? false
    }

    private static func isAvailable(_ family: String) -> Bool {
        CTFontCopyFamilyName(font(family: family, size: 12)) as String == family
    }

    private static func font(family: String, size: CGFloat, variation: [NSNumber: NSNumber]? = nil) -> CTFont {
        var attributes: [String: Any] = [kCTFontFamilyNameAttribute as String: family]
        if let variation { attributes[kCTFontVariationAttribute as String] = variation }
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes as CFDictionary), size, nil)
    }
}

// MARK: - Artwork

/// The app's painted artwork, from Resources/Art. Nil without an app bundle (`swift run`).
/// TORTOISE_ART=<folder>, for trying new art: a picture found there is used instead.
@MainActor
enum Art {
    private static var cache: [String: NSImage] = [:]

    static func image(_ name: String) -> NSImage? {
        if let image = cache[name] { return image }
        let trial = ProcessInfo.processInfo.environment["TORTOISE_ART"]
            .map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: name) }
            .flatMap { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) ? $0 : nil }
        guard let url = trial ?? Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "Art"),
              let image = NSImage(contentsOf: url)
        else { return nil }
        cache[name] = image
        return image
    }

    /// The vista blurred, for frosted glass and the dimmed pages (made once, in memory).
    static var frostedVista: NSImage? {
        if let image = cache["vista.frosted"] { return image }
        guard let vista = image("vista.jpg"), let source = vista.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: source)
        let small = input.transformed(by: CGAffineTransform(scaleX: 768 / input.extent.width, y: 768 / input.extent.width))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 14).cropped(to: small.extent)
        guard let output = CIContext().createCGImage(blurred, from: blurred.extent) else { return nil }
        let image = NSImage(cgImage: output, size: vista.size)
        cache["vista.frosted"] = image
        return image
    }
}

extension EnvironmentValues {
    /// The window's size, for lining frosted glass up with the background.
    @Entry var windowSize: CGSize = .zero
}

/// The painted vista behind the whole window. Dimmed (blurred under a veil) behind pages with a lot
/// of text, so they stay readable.
struct NebulaBackground: View {
    var dimmed = false

    var body: some View {
        ZStack {
            Theme.ink
            if let vista = Art.image("vista.jpg") {
                Color.clear
                    .overlay {
                        ZStack {
                            Image(nsImage: vista).resizable().interpolation(.high)
                            if let frosted = Art.frostedVista {
                                Image(nsImage: frosted).resizable().interpolation(.high).opacity(dimmed ? 1 : 0)
                            }
                        }
                        .scaledToFill()
                    }
                    .clipped()
            } else {
                LinearGradient(
                    colors: [Color(hex: 0x5B1F7A), Color(hex: 0xB0388F), Color(hex: 0x2A0D45)],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
            }
            Theme.ink.opacity(dimmed ? 0.55 : 0)
        }
        .animation(.easeInOut(duration: 0.35), value: dimmed)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Glass and ornaments

/// The painting behind a glass surface, frosted: the blurred vista, placed to line up with the
/// window's background (drawn rather than a system material, so it looks the same everywhere).
struct FrostedBackdrop: View {
    var tint: Double

    @Environment(\.windowSize) private var windowSize

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if let frosted = Art.frostedVista, windowSize.width > 0 {
                    let frame = proxy.frame(in: .named(Theme.windowSpace))
                    let scale = max(windowSize.width / frosted.size.width, windowSize.height / frosted.size.height)
                    let drawn = CGSize(width: frosted.size.width * scale, height: frosted.size.height * scale)
                    Image(nsImage: frosted)
                        .resizable()
                        .frame(width: drawn.width, height: drawn.height)
                        .offset(
                            x: (windowSize.width - drawn.width) / 2 - frame.minX,
                            y: (windowSize.height - drawn.height) / 2 - frame.minY
                        )
                } else {
                    Theme.glassTint
                }
                LinearGradient(
                    colors: [Theme.glassTint.opacity(tint), Theme.glassTintDeep.opacity(min(tint + 0.15, 1))],
                    startPoint: .top,
                    endPoint: .bottom
                )
                // A sheen across the top.
                LinearGradient(colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .center)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        // The painting inside is window-sized (shifted to line up); clipping limits only what's
        // drawn, not where clicks land, so without this it would catch clicks all over the window.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Frosted plum glass with a lit edge.
struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 18
    var tint = 0.5

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                FrostedBackdrop(tint: tint)
                    .clipShape(shape)
                    .shadow(color: Color(hex: 0x12021C, opacity: 0.45), radius: 20, y: 10)
            }
            .overlay { shape.strokeBorder(Theme.trim, lineWidth: 1) }
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 18, tint: Double = 0.5) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, tint: tint))
    }

    /// Lettering set on the painting: a dark edge below and a soft shadow around.
    func paintedLettering() -> some View {
        shadow(color: Theme.letterShadow, radius: 0, x: 0, y: 2)
            .shadow(color: .black.opacity(0.4), radius: 12)
    }
}

struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.closeSubpath()
        }
    }
}

/// A fine line with a diamond in the middle, fading out at both ends.
struct OrnamentDivider: View {
    static let height: CGFloat = 9

    var body: some View {
        HStack(spacing: 6) {
            LinearGradient(colors: [.clear, Theme.accentBright.opacity(0.95)], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1.25)
            Diamond().stroke(Theme.accentBright, lineWidth: 1.25).frame(width: 9, height: 9)
            LinearGradient(colors: [Theme.accentBright.opacity(0.95), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1.25)
        }
        .shadow(color: Theme.letterShadow, radius: 2)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The ornament line under this view, centred on it: `overhang` points wider than it on each side
    /// (narrower when negative), `gap` points below it.
    func ornamentBelow(gap: CGFloat = 6, overhang: CGFloat = 0) -> some View {
        padding(.bottom, gap + OrnamentDivider.height)
            .overlay(alignment: .bottom) {
                OrnamentDivider()
                    .padding(.horizontal, -overhang)
                    .frame(height: OrnamentDivider.height)
            }
    }
}

/// A thin line between rows.
struct RowRule: View {
    var body: some View {
        Theme.rule.frame(height: 1).accessibilityHidden(true)
    }
}

// MARK: - Headings

/// A page's title on the painting, with the page's own controls on the right.
struct PageHeader<Accessory: View>: View {
    let title: String
    let accessory: Accessory

    init(_ title: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(title)
                .font(Theme.display(32))
                .foregroundStyle(Theme.heading)
                .paintedLettering()
                .accessibilityAddTraits(.isHeader)
                .ornamentBelow(gap: 6, overhang: 12)
                // The title moves the window. Only the title: a window drag claims the mouse as it goes
                // down, so buttons inside its area would never get their click.
                .contentShape(.rect)
                .gesture(WindowDragGesture())
            Spacer(minLength: 16)
            accessory
        }
        .padding(.horizontal, 26)
        .padding(.top, 34) // clear of the hidden title bar, which takes the clicks there
        .padding(.bottom, 12)
    }
}

/// A form section's heading.
struct PanelTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        HStack(spacing: 7) {
            Diamond().fill(Theme.accent).frame(width: 6, height: 6)
            Text(text)
                .font(Theme.display(15))
                .foregroundStyle(Theme.accentBright)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A round glass slot with a status symbol in its colour.
struct IconSlot: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        ZStack {
            Circle().fill(Theme.glassTintDeep.opacity(0.85))
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.6), radius: 6)
            Circle().strokeBorder(tint.opacity(0.9), lineWidth: 2)
        }
        .frame(width: 52, height: 52)
        .shadow(color: tint.opacity(0.35), radius: 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// The big glowing button: Play and its stand-ins (Choose Folder…, etc.).
struct PlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlayButton(configuration: configuration)
    }
}

/// Glass buttons; `prominent` ones glow pink-violet like a small Play button.
struct GlassButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButton(configuration: configuration, prominent: prominent)
    }
}

/// Small square glass buttons for a symbol (back, reload…).
struct GlassIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassIconButton(configuration: configuration)
    }
}

/// A text link in the accent colour.
struct ThemeLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ThemeLink(configuration: configuration)
    }
}

extension ButtonStyle where Self == PlayButtonStyle {
    static var play: PlayButtonStyle { PlayButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glass: GlassButtonStyle { GlassButtonStyle() }
    static var glassProminent: GlassButtonStyle { GlassButtonStyle(prominent: true) }
}

extension ButtonStyle where Self == GlassIconButtonStyle {
    static var glassIcon: GlassIconButtonStyle { GlassIconButtonStyle() }
}

extension ButtonStyle where Self == ThemeLinkButtonStyle {
    static var themeLink: ThemeLinkButtonStyle { ThemeLinkButtonStyle() }
}

/// Hot pink into violet, with a gloss on the upper half.
private func actionFill(lit: Bool) -> some View {
    ZStack {
        LinearGradient(
            colors: [lit ? Color(hex: 0xFF66D6) : Theme.actionBright, Theme.action, Theme.actionDark],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0)], startPoint: .top, endPoint: .center)
    }
}

private let actionEdge = LinearGradient(
    colors: [Color(hex: 0xFFD8F5), Theme.accent.opacity(0.75), Color(hex: 0xB78CFF, opacity: 0.75)],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
)

/// A keyboard-focus ring in the theme's colours (the system's blue one is turned off app-wide).
private struct FocusRing: ViewModifier {
    let shape: RoundedRectangle
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused {
                shape.inset(by: -3).stroke(Theme.accentBright.opacity(0.9), lineWidth: 2)
            }
        }
    }
}

private struct PlayButton: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let lit = isEnabled && hovering
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 18) {
            configuration.label
                .textCase(.uppercase)
                .font(Theme.display(31))
                .foregroundStyle(Theme.heading)
                .shadow(color: Color(hex: 0x4A0A55, opacity: 0.8), radius: 0, x: 0, y: 2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if isEnabled {
                Image(systemName: "chevron.right")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .padding(.horizontal, 36)
        .frame(minWidth: 260, minHeight: 66)
        .background { actionFill(lit: lit).clipShape(shape) }
        .overlay { shape.strokeBorder(actionEdge, lineWidth: 1.5) }
        .shadow(color: Theme.glow.opacity(isEnabled ? (lit ? 0.8 : 0.5) : 0), radius: lit ? 24 : 16)
        .modifier(FocusRing(shape: shape))
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .brightness(configuration.isPressed ? -0.06 : 0)
        .saturation(isEnabled ? 1 : 0.2)
        .opacity(isEnabled ? 1 : 0.6)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: hovering)
        .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct GlassButton: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let lit = isEnabled && hovering
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .font(Theme.display(14.5))
            .foregroundStyle(prominent || lit ? Theme.accentBright : Theme.text)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 32)
            .background {
                if prominent {
                    actionFill(lit: lit).clipShape(shape)
                } else {
                    FrostedBackdrop(tint: lit ? 0.6 : 0.45).clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    prominent
                        ? AnyShapeStyle(actionEdge)
                        : lit ? AnyShapeStyle(Theme.accent.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(0.24)),
                    lineWidth: 1
                )
            }
            .shadow(color: prominent || lit ? Theme.glow.opacity(isEnabled ? 0.4 : 0) : .clear, radius: 9)
            .modifier(FocusRing(shape: shape))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

private struct GlassIconButton: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let lit = isEnabled && hovering
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(lit ? Theme.accentBright : Theme.accent)
            .frame(width: 34, height: 32)
            .background { FrostedBackdrop(tint: lit ? 0.6 : 0.45).clipShape(shape) }
            .overlay { shape.strokeBorder(lit ? Theme.accent.opacity(0.85) : Color.white.opacity(0.24), lineWidth: 1) }
            .modifier(FocusRing(shape: shape))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .contentShape(shape)
            .onHover { hovering = $0 }
    }
}

private struct ThemeLink: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        configuration.label
            .foregroundStyle(isEnabled ? (hovering ? Theme.accentBright : Theme.accent) : Theme.textDim.opacity(0.6))
            .underline(hovering && isEnabled, color: Theme.accent)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
            .onHover { hovering = $0 }
    }
}

// MARK: - Controls

/// Tabs as lettering, the chosen one underlined in pink.
struct FantasyTabs<Value: Hashable>: View {
    struct Tab: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    @Binding var selection: Value
    let tabs: [Tab]

    var body: some View {
        HStack(spacing: 22) {
            ForEach(tabs) { tab in
                let chosen = tab.value == selection
                Button { selection = tab.value } label: {
                    VStack(spacing: 5) {
                        Text(tab.title)
                            .font(Theme.display(16))
                            .foregroundStyle(chosen ? Theme.accentBright : Theme.textDim)
                            .paintedLettering()
                        Capsule()
                            .fill(
                                chosen
                                    ? AnyShapeStyle(LinearGradient(colors: [Theme.actionBright, Theme.actionDark], startPoint: .leading, endPoint: .trailing))
                                    : AnyShapeStyle(Color.clear)
                            )
                            .frame(height: 2)
                            .shadow(color: chosen ? Theme.glow.opacity(0.7) : .clear, radius: 4)
                    }
                    .fixedSize()
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

/// A glass search field.
struct FantasySearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textDim)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .foregroundStyle(Theme.text)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textDim)
                    .help("Clear")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 220, height: 32)
        .background { FrostedBackdrop(tint: 0.6).clipShape(shape) }
        .overlay(shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
    }
}

/// Progress as a glowing bar: pink into violet filling a glass trough, a spark on its leading edge.
/// Without a fraction, a glow sweeps across (still, with Reduce Motion).
struct CastBar: View {
    var fraction: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Color.black.opacity(0.35)
                if let fraction {
                    let filled = width * min(max(fraction, 0), 1)
                    fill.frame(width: filled)
                    if fraction > 0 && fraction < 1 {
                        Capsule().fill(Color.white)
                            .frame(width: 3)
                            .blur(radius: 1.5)
                            .offset(x: max(filled - 2, 0))
                    }
                } else if reduceMotion {
                    fill.opacity(0.45)
                } else {
                    TimelineView(.animation) { context in
                        let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        fill.frame(width: width * 0.3)
                            .mask(LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing))
                            .offset(x: width * 1.3 * phase - width * 0.3)
                    }
                }
                Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            }
            .clipShape(Capsule())
            .shadow(color: Theme.glow.opacity(0.35), radius: 6)
        }
        .frame(height: 12)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "In progress")
    }

    private var fill: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xFF8BDF), Theme.actionBright, Theme.actionDark],
                startPoint: .leading,
                endPoint: .trailing
            )
            LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)
        }
    }
}
