import AppKit
import SwiftUI

@main
struct TortoiseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = LauncherModel()

    var body: some Scene {
        Window("Tortoise", id: "main") {
            ContentView()
                .environment(model)
                .modifier(DelegateHookup(appDelegate: appDelegate, model: model))
                // The window resizes from 860×628 to 1440×960. Any larger and the cards look lost on the
                // painting (1440×960 is its own 3:2 shape). The heights here are 28 pt less: SwiftUI
                // adds the strip under the hidden title bar to them.
                .frame(minWidth: 860, maxWidth: 1440, minHeight: 600, maxHeight: 932)
                // Full screen would ignore the limit, so the green button zooms to the largest size instead.
                .windowFullScreenBehavior(.disabled)
        }
        .defaultSize(width: 1040, height: 720)
        .windowResizability(.contentSize) // the window takes its limits from the frame above
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .help) {
                Button(model.collectingLogs ? "Exporting Diagnostics…" : "Export Diagnostics…") {
                    model.exportRedactedDiagnostics()
                }
                .disabled(model.collectingLogs)
                Button("Show Launch Log") {
                    model.showLaunchLog()
                }
            }
        }
    }
}

/// Gives the app delegate the model, and a way to open the window again after "Quit Launcher Only".
private struct DelegateHookup: ViewModifier {
    let appDelegate: AppDelegate
    let model: LauncherModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            appDelegate.model = model
            let openWindow = openWindow
            appDelegate.openMainWindow = { openWindow(id: "main") }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Opens the main window when it was closed.
    var openMainWindow: (() -> Void)?

    /// What a second copy tells the first: come back (it waits out of sight after "Quit Launcher Only").
    private static let comeBackNotification = Notification.Name("org.tortoise.launcher.comeBack")

    /// Out of sight (no Dock icon) the copy waiting after "Quit Launcher Only" isn't one macOS
    /// brings back when the app is opened again: it starts a second one. That one asks the first to
    /// come back and ends before showing anything. Only an out-of-sight copy is asked: a copy with
    /// its Dock icon may be one that's updating itself, which opens the new version before it quits.
    /// (Not for snapshots, which run beside the player's own launcher.)
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["TORTOISE_SNAPSHOT"] == nil,
              let id = Bundle.main.bundleIdentifier else { return }
        let waiting = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != getpid() && !$0.isTerminated && $0.activationPolicy == .accessory }
        if !waiting.isEmpty {
            DistributedNotificationCenter.default().postNotificationName(
                Self.comeBackNotification, object: nil, userInfo: nil, deliverImmediately: true
            )
            exit(0)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Self.comeBackNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.comeBack() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when started straight from `swift run`, without an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["TORTOISE_SNAPSHOT"] {
            Task {
                // TORTOISE_SNAPSHOT_DELAY=15: wait longer before capturing.
                let delay = environment["TORTOISE_SNAPSHOT_DELAY"].flatMap(Double.init) ?? 5
                try? await Task.sleep(for: .seconds(delay))
                // TORTOISE_SNAPSHOT_HEIGHT=1600 / _WIDTH=860: another window size.
                let height = environment["TORTOISE_SNAPSHOT_HEIGHT"].flatMap(Double.init)
                let width = environment["TORTOISE_SNAPSHOT_WIDTH"].flatMap(Double.init)
                if height != nil || width != nil,
                   let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) {
                    window.setContentSize(NSSize(
                        width: width ?? window.contentLayoutRect.width,
                        height: height ?? window.contentLayoutRect.height
                    ))
                }
                try? await Task.sleep(for: .seconds(1))
                Self.snapshot(to: URL(filePath: path))
            }
        }
    }

    /// Development aid: writes the main window, as the app draws it, to a PNG (and a sheet open
    /// on it to `<file>.sheet.png`). Unlike `screencapture`, this needs no Screen Recording permission.
    static func snapshot(to url: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && !$0.isSheet }) else { return }
        write(window, to: url)
        if let sheet = window.attachedSheet {
            write(sheet, to: URL(filePath: url.path(percentEncoded: false) + ".sheet.png"))
        }
    }

    private static func write(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The app's model, once its window is up.
    var model: LauncherModel?

    /// Closing the window quits the launcher, except while the game runs: then it stays in the Dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(model?.gameIsRunning ?? false)
    }

    /// Quitting while the game runs asks whether the game goes too. "Quit Launcher Only" doesn't
    /// end the process: it closes the window, leaves the Dock and waits for the game, then quits
    /// (see `LauncherModel.waitInBackground`). For logging out, restarting or shutting down it
    /// doesn't ask: it ends the game, then quits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.gameIsRunning else { return .terminateNow }
        if !Self.quitBySystem && !model.waitingInBackground {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Tortoise is still running"
            alert.informativeText = "Quit just the launcher and keep playing (it closes now and lets go once you leave "
                + "the game), or quit the game with it."
            alert.addButton(withTitle: "Quit Launcher Only")
            alert.addButton(withTitle: "Quit Game and Launcher")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                goToBackground(model)
                return .terminateCancel
            case .alertSecondButtonReturn:
                break
            default:
                return .terminateCancel
            }
        }
        Task {
            await model.quitGameAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// "Quit Launcher Only": the window closes and the Dock icon goes; the launcher waits for the game.
    private func goToBackground(_ model: LauncherModel) {
        model.waitInBackground()
        for window in NSApp.windows where window.isVisible { window.close() }
        NSApp.setActivationPolicy(.accessory)
    }

    /// Opened again (from Finder, Launchpad or Spotlight) while it waited for the game: back as it was.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        comeBack()
        return true
    }

    private func comeBack() {
        guard let model, model.waitingInBackground else { return }
        model.returnFromBackground()
        NSApp.setActivationPolicy(.regular)
        if !NSApp.windows.contains(where: { $0.isVisible && !$0.isSheet && $0.contentView != nil }) { openMainWindow?() }
        NSApp.activate()
    }

    /// A quit for logging out, restarting or shutting down: no time for questions.
    private static var quitBySystem: Bool {
        guard let reason = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue
        else { return false }
        return [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAEShowShutdownDialog, kAERestart, kAEShutDown]
            .map { OSType($0) }.contains(reason)
    }
}
