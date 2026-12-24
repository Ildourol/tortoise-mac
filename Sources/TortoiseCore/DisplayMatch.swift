import Foundation

#if os(macOS)
import IOKit.ps
#endif

/// Power source detection for battery-only FPS limits.
public enum PowerSource {
    /// Whether the Mac currently runs on battery power.
    public static var isOnBattery: Bool {
        #if os(macOS)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return (type as String) == kIOPMBatteryPowerKey
        #else
        return false
        #endif
    }

    /// Whether the Mac has an internal battery (e.g., MacBook Air M4 = true, Mac mini = false).
    public static var hasBattery: Bool {
        #if os(macOS)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return false }
        return sources.contains { source in
            let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            return description?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
        #else
        return false
        #endif
    }
}

/// Dimensions of the display the game opens on.
public struct DisplayInfo: Sendable, Equatable {
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let pointWidth: Int
    public let pointHeight: Int

    public init(pixelWidth: Int, pixelHeight: Int, pointWidth: Int, pointHeight: Int) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
    }

    public var isRetina: Bool { pixelWidth > pointWidth }

    /// Native pixel resolution on Retina displays, logical points otherwise.
    public var gameResolution: String {
        isRetina ? "\(pixelWidth)x\(pixelHeight)" : "\(pointWidth)x\(pointHeight)"
    }
}

/// Display, renderer color, FPS limit, and Metal HUD options applied before launch.
/// Derived from `upstream/octomac/Sources/OctoCore/DisplayMatch.swift` (reusing `TortoiseCore.ConfigWtf`).
public struct DisplayOptions: Sendable, Equatable, Codable {
    public enum WindowMode: String, Sendable, Codable, CaseIterable {
        case fullscreen, windowed, maximized
        /// Leave `gxWindow` / `gxMaximize` untouched in `WTF/Config.wtf`.
        case game
    }

    public enum Resolution: String, Sendable, Codable, CaseIterable {
        /// Match the display's native pixels (Retina on) or logical points (Retina off).
        case matchDisplay
        /// Leave `gxResolution` untouched in `WTF/Config.wtf`.
        case game
    }

    public enum Retina: String, Sendable, Codable, CaseIterable {
        case automatic, on, off
    }

    /// How MTLd3D converts game sRGB output for the display.
    public enum Colors: String, Sendable, Codable, CaseIterable {
        case accurate
        case vivid

        public var mtld3dColorSpace: String { self == .accurate ? "accurate" : "passthrough" }
    }

    /// Apple's `MTL_HUD_ALIGNMENT` placement (default top-center avoids WoW's minimap).
    public enum HUDPosition: String, Sendable, Codable, CaseIterable {
        case topLeft = "topleft", topCenter = "topcenter", topRight = "topright"
        case centerLeft = "centerleft", center = "centered", centerRight = "centerright"
        case bottomLeft = "bottomleft", bottomCenter = "bottomcenter", bottomRight = "bottomright"
    }

    public enum Pacing: String, Sendable, Codable {
        case responsive, smooth, driver
    }
    public enum Cursor: Int, Sendable, Codable {
        case automatic = 0, normal = 1, double = 2, triple = 3
    }
    public var shaderCache = true
    public var pacing: Pacing = .responsive
    public var cursor: Cursor = .automatic
    public var rawMouse = true

    public var windowMode: WindowMode
    public var resolution: Resolution
    public var retina: Retina
    public var colors: Colors
    public var hudPosition: HUDPosition
    /// Frame-rate cap (0 = uncapped).
    public var frameRateLimit: Int
    /// Apply `frameRateLimit` only when starting on battery power.
    public var limitOnBatteryOnly: Bool

    public init(
        windowMode: WindowMode = .game,
        resolution: Resolution = .matchDisplay,
        retina: Retina = .automatic,
        colors: Colors = .vivid,
        hudPosition: HUDPosition = .topCenter,
        frameRateLimit: Int = 0,
        limitOnBatteryOnly: Bool = false
    ) {
        self.windowMode = windowMode
        self.resolution = resolution
        self.retina = retina
        self.colors = colors
        self.hudPosition = hudPosition
        self.frameRateLimit = max(0, frameRateLimit)
        self.limitOnBatteryOnly = limitOnBatteryOnly
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shaderCache = try container.decodeIfPresent(Bool.self, forKey: .shaderCache) ?? true
        pacing = try container.decodeIfPresent(Pacing.self, forKey: .pacing) ?? .responsive
        cursor = try container.decodeIfPresent(Cursor.self, forKey: .cursor) ?? .automatic
        rawMouse = try container.decodeIfPresent(Bool.self, forKey: .rawMouse) ?? true
        windowMode = try container.decodeIfPresent(WindowMode.self, forKey: .windowMode) ?? .game
        resolution = try container.decodeIfPresent(Resolution.self, forKey: .resolution) ?? .matchDisplay
        retina = try container.decodeIfPresent(Retina.self, forKey: .retina) ?? .automatic
        colors = try container.decodeIfPresent(Colors.self, forKey: .colors) ?? .vivid
        hudPosition = try container.decodeIfPresent(HUDPosition.self, forKey: .hudPosition) ?? .topCenter
        frameRateLimit = max(0, try container.decodeIfPresent(Int.self, forKey: .frameRateLimit) ?? 0)
        limitOnBatteryOnly = try container.decodeIfPresent(Bool.self, forKey: .limitOnBatteryOnly) ?? false
    }

    public func frameRateLimit(onBattery: Bool) -> Int {
        limitOnBatteryOnly && !onBattery ? 0 : frameRateLimit
    }

    public func usesRetina(on display: DisplayInfo) -> Bool {
        plan(for: display).retina
    }

    public func matchedResolution(for display: DisplayInfo) -> String {
        usesRetina(on: display)
            ? "\(display.pixelWidth)x\(display.pixelHeight)"
            : "\(display.pointWidth)x\(display.pointHeight)"
    }

    public func plan(for display: DisplayInfo) -> (retina: Bool, config: [(name: String, value: String)]) {
        let effectiveRetina: Bool = switch retina {
        case .automatic: display.isRetina
        case .on: true
        case .off: false
        }
        var config: [(String, String)] = []
        if resolution == .matchDisplay {
            config.append(("gxResolution", effectiveRetina ? "\(display.pixelWidth)x\(display.pixelHeight)" : "\(display.pointWidth)x\(display.pointHeight)"))
        }
        switch windowMode {
        case .fullscreen: config += [("gxWindow", "0"), ("gxMaximize", "0")]
        case .windowed: config += [("gxWindow", "1"), ("gxMaximize", "0")]
        case .maximized: config += [("gxWindow", "1"), ("gxMaximize", "1")]
        case .game: break
        }
        return (effectiveRetina, config)
    }
}

public extension GameLauncher {
    /// Applies Wine's Mac Driver Retina mode and `WTF/Config.wtf` display keys (backing up the
    /// original `Config.wtf` first via `RealmlistManager.ensureOriginalBackups`).
    func matchDisplay(
        _ display: DisplayInfo,
        options: DisplayOptions = DisplayOptions(),
        for clientRoot: URL
    ) async throws -> String? {
        let plan = options.plan(for: display)
        var changes: [String] = []
        let driver = macDriverSettings()
        var updates: [(String, Bool)] = []
        if driver.retina != plan.retina { updates.append(("RetinaMode", plan.retina)) }
        if runtime == .fex && driver.rawMouse != options.rawMouse {
            updates.append(("UseGCMouse", options.rawMouse))
        }
        if !updates.isEmpty {
            let env = baseEnvironment()
            for (key, enabled) in updates {
                let value = enabled ? "y" : "n"
                let result = try await ToolRunner.run(
                    wineLoader,
                    ["reg", "add", #"HKCU\Software\Wine\Mac Driver"#, "/v", key, "/t", "REG_SZ", "/d", value, "/f"],
                    environment: env, timeout: .seconds(60)
                )
                guard result.succeeded else { throw RuntimeError.toolFailed("Setting " + key, result.output) }
                changes.append(key + " " + value)
            }
            let drained = try await ToolRunner.run(wineServer, ["-w"], environment: env, timeout: .seconds(60))
            guard drained.succeeded else { throw RuntimeError.toolFailed("Flushing driver settings", drained.output) }
        }
        if !plan.config.isEmpty {
            _ = try RealmlistManager.ensureOriginalBackups(in: clientRoot)
        }
        for (name, value) in plan.config {
            guard try ConfigWtf.set(name, to: value, in: clientRoot) else { continue }
            switch name {
            case "gxResolution": changes.append("resolution \(value)")
            case "gxWindow": changes.append(value == "1" ? "windowed" : "fullscreen")
            case "gxMaximize" where value == "1": changes.append("maximized")
            default: break
            }
        }
        return changes.isEmpty ? nil : "Display settings applied: \(changes.joined(separator: ", "))."
    }

    func macDriverSettings() -> (retina: Bool, rawMouse: Bool) {
        let registry = prefixDirectory.appending(path: "user.reg", directoryHint: .notDirectory)
        guard SafeFileInfo(lstatAt: registry)?.isRegularFile == true,
              let text = try? String(contentsOf: registry, encoding: .utf8)
        else { return (false, true) }
        var result = (retina: false, rawMouse: true)
        var inDriver = false
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("[") {
                if inDriver { break }
                inDriver = line.lowercased().hasPrefix(#"[software\\wine\\mac driver]"#)
            } else if inDriver {
                let lower = line.lowercased()
                if lower.hasPrefix(#""retinamode"="#) { result.retina = lower.contains(#"="y""#) }
                if lower.hasPrefix(#""usegcmouse"="#) { result.rawMouse = lower.contains(#"="y""#) }
            }
        }
        return result
    }
}

public extension DisplayOptions {
    /// Conservative starting points, not measured frame rates.
    static func recommended(memory: UInt64, graphicsBudget: UInt64? = nil,
                            chip: String = "", refreshHz: Int = 60) -> Self {
        let constrained = graphicsBudget.map { $0 > 0 && $0 <= (6 << 30) } ?? false
        if constrained || memory <= (8 << 30) {
            return Self(retina: .off, frameRateLimit: 60)
        }
        guard chip.hasPrefix("Apple M") else {
            return Self(frameRateLimit: 60, limitOnBatteryOnly: true)
        }
        let premium = [" Pro", " Max", " Ultra"].contains { chip.contains($0) }
        let early = chip == "Apple M1" || chip == "Apple M2"
        let target = premium ? 120 : early ? 60 : 90
        let cap = [120, 90, 60, 40, 30].first { $0 <= min(target, refreshHz) } ?? 60
        return Self(retina: early ? .off : .automatic, frameRateLimit: cap)
    }
}

public extension DisplayOptions {
    enum Preset: String, CaseIterable, Sendable {
        case battery = "Battery · 30 FPS"
        case balanced = "Balanced · up to 60 FPS"
        case performance = "Performance · up to 120 FPS"
        case ultra = "Ultra · native resolution"
    }

    func applying(_ preset: Preset, refreshHz: Int) -> Self {
        var result = self
        let target: Int
        switch preset {
        case .battery: target = 30
        case .balanced: target = 60
        case .performance, .ultra: target = 120
        }
        let ceiling = min(target, refreshHz > 0 ? refreshHz : 60)
        result.frameRateLimit = [120, 90, 60, 40, 30].first { $0 <= ceiling } ?? 30
        result.limitOnBatteryOnly = false
        result.resolution = .matchDisplay
        result.retina = preset == .battery || preset == .performance ? .off : .automatic
        result.pacing = preset == .performance ? .responsive : .smooth
        return result
    }

    func performanceSummary(renderer: Renderer, onBattery: Bool) -> String {
        let cap = frameRateLimit(onBattery: onBattery)
        let budget = cap > 0 ? String(format: "%d FPS · %.2f ms per frame", cap, 1000.0 / Double(cap)) : "Uncapped"
        let mode = onBattery ? "Battery" : "External power"
        let input = rawMouse ? "Raw mouse on" : "Raw mouse off"
        let base = "\(mode) · \(budget) · Retina \(retina.rawValue) · \(input)"
        guard renderer == .dxvk else { return "Metal · " + base }
        let latency = pacing == .responsive ? "Low latency" : pacing == .smooth ? "Smooth" : "Driver default"
        let cache = shaderCache ? "Cache on" : "Cache off"
        let size = cursor == .automatic ? "auto" : "\(cursor.rawValue)×"
        return "DXVK · \(base) · \(latency) · \(cache) · Cursor \(size)"
    }
}
