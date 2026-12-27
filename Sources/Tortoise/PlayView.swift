import AppKit
import SwiftUI
import TortoiseCore

struct PlayView: View {
    @Binding var selection: SidebarItem
    @State private var pageIndex = 0
    @State private var snapshot: RealmSnapshot?
    @State private var checking = false
    @State private var statusError: String?
    @State private var statusTask: Task<Void, Never>?
    @Environment(LauncherModel.self) private var model
    @State private var showingWarnings = false
    @State private var confirmRegistration = false
    @State private var choosingFolder = false
    /// The page's size. The layout follows it, not what happens to fit: a scroll bar coming and
    /// going would otherwise switch the layout back and forth.
    @State private var page = CGSize.zero

    private var wide: Bool { page.width == 0 || page.width >= 800 }
    private var tall: Bool { page.height == 0 || page.height >= 640 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: tall ? 16 : 12) {
                    title
                    statusCard
                    serverAndLaunchCard
                    if let message = model.errorMessage {
                        MessageBanner(
                            text: message,
                            systemImage: "exclamationmark.triangle.fill",
                            tint: Theme.warning,
                            copyable: true
                        ) {
                            model.errorMessage = nil
                        }
                    }
                    if let notice = model.notice {
                        MessageBanner(
                            text: noticeText(notice),
                            systemImage: notice.isError ? "exclamationmark.triangle.fill" : "info.circle.fill",
                            tint: notice.isError ? Theme.warning : Theme.accent,
                            reveal: notice.revealURL
                        ) {
                            model.notice = nil
                        }
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, tall ? 40 : 24)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { page = $0 }
            // What continues below the buttons fades out instead of ending in a hard edge.
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                }
            }
            if let problem = model.launchProblem {
                VStack(alignment: .leading, spacing: 6) {
                    Text(problem).foregroundStyle(Theme.warning).lineLimit(4).textSelection(.enabled)
                    HStack {
                        Button("Review Mods") { selection = .mods }
                        Button("Show Log") { model.showLaunchLog() }
                        Button("Dismiss") { model.launchProblem = nil }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 30)
            } else if model.vanillaSession {
                Text("VanillaFixes session active. No game window? Use Command-Tab to check for a DLL confirmation prompt.")
                    .foregroundStyle(Theme.warning).padding(.horizontal, 30)
            }
            if model.useVanillaFixesIfPresent && model.activity == .idle && model.clientFolder != nil {
                Button("Play once without VanillaFixes") { Task { await model.play(direct: true) } }
                    .disabled(isBusy || model.gameIsRunning)
                    .padding(.horizontal, 30)
            }
            actionBar
        }
        .navigationTitle("Play")
        .onChange(of: model.selectedServer) { _, _ in
            statusTask?.cancel()
            statusTask = nil
            checking = false
            snapshot = nil
            statusError = nil
            pageIndex = 0
        }
        .confirmationDialog("Save the current files as the integrity baseline?", isPresented: $confirmRegistration, titleVisibility: .visible) {
            Button("Register in Place") { Task { await model.importInPlace() } }
        } message: { Text("This replaces the previous local baseline. It does not verify the publisher.") }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                Task { await model.chooseClientFolder(url) }
            }
        }
    }

    // MARK: - Title

    private var title: some View {
        VStack(alignment: .leading, spacing: tall ? 10 : 6) {
            Text("Tortoise")
                .font(Theme.display(tall ? 64 : 50))
                .foregroundStyle(Theme.heading)
                .paintedLettering()
                .accessibilityAddTraits(.isHeader)
            Text("Turtle WoW 1.18.1 · Apple Silicon")
                .textCase(.uppercase)
                .font(Theme.display(15))
                .tracking(2.4)
                .foregroundStyle(.white)
                .paintedLettering()
                .ornamentBelow(gap: tall ? 10 : 6, overhang: -12)
        }
        .contentShape(.rect)
        .gesture(WindowDragGesture())
    }

    // MARK: - Status Card

    private struct Headline {
        var symbol: String
        var tint: Color
        var title: String
        var detail: String
    }

    private var headline: Headline {
        switch model.activity {
        case .inspecting:
            return Headline(
                symbol: "magnifyingglass",
                tint: Theme.accent,
                title: "Inspecting client…",
                detail: "Reading WoW.exe, Data archives, and configuration files."
            )
        case .importing(let step):
            return Headline(
                symbol: "square.and.arrow.down.fill",
                tint: Theme.accent,
                title: "Importing client…",
                detail: step
            )
        case .verifying:
            return Headline(
                symbol: "checkmark.shield.fill",
                tint: Theme.accent,
                title: "Verifying client integrity…",
                detail: "Checking files against the local import manifest."
            )
        case .preparing(let step):
            return Headline(
                symbol: "gearshape.2.fill",
                tint: Theme.accent,
                title: "Preparing launch…",
                detail: step
            )
        case .starting:
            return Headline(
                symbol: "hourglass",
                tint: Theme.accent,
                title: "Starting Turtle WoW…",
                detail: "The game window will appear shortly."
            )
        case .playing:
            return Headline(
                symbol: "gamecontroller.fill",
                tint: Theme.good,
                title: model.vanillaSession ? "VanillaFixes session active" : "Turtle WoW is running",
                detail: "Quit the game before changing addons or mods."
            )
        case .idle:
            break
        }

        switch model.health {
        case .noFolder:
            return Headline(
                symbol: "folder.badge.questionmark",
                tint: Theme.textDim,
                title: "Choose your Turtle WoW folder",
                detail: "Select an existing clean Turtle WoW 1.18.1 client directory."
            )
        case .invalid(let reason):
            return Headline(
                symbol: "exclamationmark.triangle.fill",
                tint: Theme.warning,
                title: "Client folder needs attention",
                detail: reason
            )
        case .ready(let report):
            let build = buildLabel(for: report)
            let warningSuffix = report.warnings.isEmpty ? "" : " (\(report.warnings.count) warning\(report.warnings.count == 1 ? "" : "s") in inspection)"
            return Headline(
                symbol: "checkmark.circle.fill",
                tint: report.warnings.isEmpty ? Theme.good : Theme.warning,
                title: "Client ready",
                detail: "\(build)\(warningSuffix)."
            )
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                IconSlot(systemImage: headline.symbol, tint: headline.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline.title)
                        .font(Theme.display(25))
                        .foregroundStyle(.white)
                    if case .ready(let report) = model.health, !report.warnings.isEmpty, model.activity == .idle {
                        Button { showingWarnings = true } label: {
                            Label(headline.detail, systemImage: "exclamationmark.triangle.fill")
                                .font(Theme.display(15)).foregroundStyle(Theme.warning)
                        }
                        .buttonStyle(.plain)
                        .help("Show inspection warnings")
                        .popover(isPresented: $showingWarnings) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Inspection warnings").font(.headline)
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 12) {
                                        ForEach(Array(report.warnings.enumerated()), id: \.offset) { _, warning in
                                            Text(warning).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                        }
                                        if case .unknownBinary = report.signatureDecision {
                                            Text("An unknown checksum means this build has not been verified. Check your client source before playing. This warning alone does not indicate corruption.")
                                                .foregroundStyle(.secondary)
                                        }
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Button("Done") { showingWarnings = false }.keyboardShortcut(.defaultAction)
                            }.padding().frame(width: 410, height: 245)
                        }
                    } else {
                        Text(headline.detail).font(Theme.display(15)).foregroundStyle(Theme.textDim)
                    }
                }
                Spacer()
            }
            .padding(20)

            progressSection

            RowRule().padding(.horizontal, 20)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                GridRow {
                    InfoLabel("Client")
                    HStack(spacing: 6) {
                        InfoValue(model.clientFolder?.displayPath ?? "Not chosen")
                        if let folder = model.clientFolder,
                           FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
                            Button { NSWorkspace.shared.activateFileViewerSelecting([folder]) } label: {
                                Image(systemName: "arrow.up.forward.square")
                            }
                            .buttonStyle(.themeLink)
                            .help("Show in Finder")
                            .accessibilityLabel("Show the client folder in Finder")
                        }
                    }
                    InfoLabel("Build")
                    InfoValue(model.inspection.map(buildLabel(for:)) ?? "Unknown")
                }
                GridRow {
                    InfoLabel("Server")
                    InfoValue(model.selectedServer.map { "\($0.name) (\($0.formattedAddress))" } ?? "Client realmlist")
                    InfoLabel("Runtime")
                    InfoValue(runtimeSummary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .glassPanel()
    }

    @ViewBuilder
    private var progressSection: some View {
        switch model.activity {
        case .importing, .verifying, .starting:
            CastBar(fraction: nil)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        case .preparing:
            VStack(alignment: .leading, spacing: 6) {
                if let progress = model.runtimeProgress, progress.bytesTotal > 0 {
                    let fraction = Double(progress.bytesDone) / Double(progress.bytesTotal)
                    CastBar(fraction: fraction)
                    HStack {
                        Text(progress.step)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("\(progress.bytesDone.byteString) / \(progress.bytesTotal.byteString)")
                            .monospacedDigit()
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                } else {
                    CastBar(fraction: nil)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        default:
            EmptyView()
        }
    }

    // MARK: - Bottom Server & Launch Summary Card

    private var serverAndLaunchCard: some View {
        VStack(spacing: 12) {
            if wide {
                HStack(spacing: 16) {
                    news
                    realm.frame(width: 270)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                realm
                news
            }
            if model.installedAddons.contains(where: { $0.canUpdate }) || model.addonError != nil || model.addonMessage != nil {
            HStack(spacing: 14) {
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Updates").font(Theme.display(16)).foregroundStyle(Theme.heading)
                    Text(model.addonError ?? model.addonMessage ?? "Check your installed Git addons for updates.")
                        .font(.caption).foregroundStyle(Theme.textDim).lineLimit(2)
                }
                Spacer()
                if !model.addonUpdates.isEmpty {
                    Button("Review (\(model.addonUpdates.count))") { selection = .addons }
                } else if model.gitAvailable && model.installedAddons.contains(where: { $0.canUpdate }) {
                    Button(model.addonBusy ? "Checking…" : "Check Updates") { Task { await model.checkAddonUpdates() } }
                        .disabled(model.addonBusy)
                } else {
                    Button("Addons") { selection = .addons }
                }
            }
            .padding(16).glassPanel(cornerRadius: 16)
            }
        }
    }

    private var realm: some View {
        VStack(alignment: .leading, spacing: 9) {
            PanelTitle("Server")
            HStack {
                Circle().fill(auditTint).frame(width: 9, height: 9)
                Text(model.selectedServer?.name ?? "Client realmlist").font(Theme.display(16)).lineLimit(1)
                Spacer()
                Button("Manage") { selection = .server }.buttonStyle(.themeLink)
            }
            if let server = model.selectedServer, server.statusEndpoint != nil {
                HStack {
                    if let snapshot {
                        Text(snapshot.online ? "Online" : "Offline").foregroundStyle(snapshot.online ? Theme.good : Theme.warning)
                        if let players = snapshot.players { Text("\(players) players") }
                    }
                    Button(checking ? "Checking…" : "Check status") {
                        statusTask?.cancel()
                        checking = true
                        statusError = nil
                        snapshot = nil
                        pageIndex = 0
                        let serverID = server.id
                        statusTask = Task {
                            do {
                                let result = try await RealmSnapshot.fetch(server)
                                guard !Task.isCancelled, model.selectedServer?.id == serverID else { return }
                                snapshot = result
                                pageIndex = 0
                                checking = false
                            } catch {
                                guard !Task.isCancelled, model.selectedServer?.id == serverID else { return }
                                statusError = error.localizedDescription
                                checking = false
                            }
                        }
                    }.disabled(checking)
                }
                if let statusError { Text(statusError).font(.caption).foregroundStyle(Theme.warning) }
            }
            Text(model.selectedServer != nil || model.realmlistAudit?.hasOctoOverride == true
                 ? auditDescription : "Choose a profile to override the client’s login address.")
                .font(.callout).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
        }
        .padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel(cornerRadius: 16, tint: 0.6)
    }

    private var news: some View {
        let notices: [(String, String, SidebarItem)] = snapshot?.announcement.map { [("Realm news", $0, .server)] } ?? []
        let slides: [(String, String, SidebarItem)] = notices + [
            ("Addon library", "\(model.installedAddons.count) installed · \(model.favoriteAddons.count) favorites. Browse community addons and manage repositories.", .addons),
            ("Optional mods", "Review verified releases, load order and your local DLLs before changing the client.", .mods),
            ("Custom patches", "\(model.patches.count) managed · \(model.patchConflicts.count) conflicts. Review local archives and backups.", .patches),
            ("Launch profile", launchSummaryText, .tweaks)
        ]
        let slide = slides[pageIndex % slides.count]
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                PanelTitle("What's New")
                Spacer()
                ForEach(slides.indices, id: \.self) { index in
                    Button { pageIndex = index } label: {
                        Circle().fill(index == pageIndex ? Theme.accent : Theme.textDim.opacity(0.45)).frame(width: 8, height: 8)
                    }.buttonStyle(.plain).accessibilityLabel(slides[index].0)
                }
                Button { pageIndex = (pageIndex + 1) % slides.count } label: {
                    Image(systemName: "chevron.right")
                }.buttonStyle(.themeLink).accessibilityLabel("Next feature")
            }
            Button(slide.0) { selection = slide.2 }.buttonStyle(.themeLink).font(Theme.display(19))
            Text(slide.1).font(.callout).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
        }
        .padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel(cornerRadius: 16, tint: 0.6)
    }

    // MARK: - Actions

    private var actionBar: some View {
        HStack(alignment: .center, spacing: 10) {
            switch model.activity {
            case .playing:
                Button("Quit Game") { model.quitGame() }
                    .help("Closes the game and everything else running in Wine.")
                Button("Show Log") { model.showLaunchLog() }
            default:
                Menu("Client") {
                    Button("Choose Folder…") { choosingFolder = true }
                    Button("Register in Place…") { confirmRegistration = true }
                        .disabled(model.clientFolder == nil)
                    Button("Show Log") { model.showLaunchLog() }
                    Button("Diagnostics") { selection = .diagnostics }
                }
                .fixedSize()
                .disabled(isBusy)
                if let folder = model.clientFolder {
                    if SafeFileInfo(lstatAt: IntegrityManifest.manifestURL(in: folder))?.isRegularFile == true {
                        Button("Verify Files") { Task { await model.verifyClientIntegrity() } }
                            .disabled(isBusy)
                    } else {
                        Button("Register…") { confirmRegistration = true }
                            .disabled(isBusy)
                            .help("Record checksums so Verify Files can check the client later.")
                    }
                }
            }
            Spacer(minLength: 12)
            if wide {
                Text("Same world\nfurther horizons")
                    .textCase(.uppercase)
                    .multilineTextAlignment(.trailing)
                    .lineSpacing(4)
                    .font(Theme.display(12))
                    .tracking(2.2)
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize()
                    .paintedLettering()
                    .ornamentBelow(gap: 6)
                    .padding(.trailing, 8)
                    .accessibilityHidden(true)
            }
            primaryButton
        }
        .padding(.horizontal, 30)
        .padding(.top, 10)
        .padding(.bottom, 24)
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch model.health {
        case .noFolder, .invalid:
            Button("Choose Folder…") { choosingFolder = true }
                .buttonStyle(.play)
                .disabled(isBusy)
        case .ready:
            if model.activity == .playing || model.gameIsRunning {
                Button(model.vanillaSession ? "Active" : "Playing") {}
                    .buttonStyle(.play)
                    .disabled(true)
            } else {
                Button("Play") { Task { await model.play() } }
                    .buttonStyle(.play)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isBusy)
            }
        }
    }

    // MARK: - Helpers

    private var isBusy: Bool {
        model.activity != .idle || model.addonBusy || model.patchBusy
    }

    private func noticeText(_ notice: LauncherModel.Notice) -> String {
        if let detail = notice.detail, !detail.isEmpty {
            return "\(notice.title): \(detail)"
        }
        return notice.title
    }

    private func buildLabel(for report: ClientInspectionReport) -> String {
        let ver = report.buildStringAt0x437C04 ?? report.exeInfo.fileVersion ?? "Unknown"
        let build = report.buildNumberAt0x437BFC.map { " (\($0))" } ?? ""
        switch report.signatureDecision {
        case .matchedProfile(let profile):
            if profile == ExeSignatureGate.tweaked7272 {
                return "\(ver)\(build) · Tweaked (read-only)"
            }
            return "\(ver)\(build) · Verified"
                + (profile.binaryPatchesAllowed ? "" : " (read-only)")
        case .unknownBinary:
            return "\(ver)\(build) · Unverified binary"
        }
    }

    private var runtimeSummary: String {
        let rt = "FEX (Experimental)"
        let ren: String
        switch model.renderer {
        case .automatic: ren = "Auto"
        case .dxvk: ren = "DXVK + KosmicKrisp"
        case .mtld3d: ren = "MTLd3D"
        }
        return "\(rt) · \(ren)"
    }

    private var auditTint: Color {
        guard let audit = model.realmlistAudit else { return Theme.textDim }
        if audit.hasOctoOverride { return Theme.danger }
        if audit.matchesProfile == true { return Theme.good }
        return Theme.warning
    }

    private var auditDescription: String {
        guard let audit = model.realmlistAudit else {
            return "Select a client folder to audit realmlist.wtf and WTF/Config.wtf."
        }
        if audit.hasOctoOverride {
            return "OctoWoW override detected in client config. Apply your server profile in the Server tab."
        }
        if audit.matchesProfile == true {
            return "realmlist.wtf and WTF/Config.wtf match this server profile."
        }
        return "Client realmlist differs from selected profile. Apply in the Server tab or on launch."
    }

    private var launchSummaryText: String {
        var parts: [String] = []
        parts.append(model.useVanillaFixesIfPresent ? "VanillaFixes enabled if present" : "Direct WoW.exe launch")
        parts.append(model.clearWDBBeforeLaunch ? "Clears WDB cache" : "Keeps WDB cache")
        parts.append("Binary patches OFF")
        return parts.joined(separator: " · ")
    }
}

private struct InfoLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Theme.display(14))
            .foregroundStyle(Theme.textDim)
            .fixedSize()
    }
}

private struct InfoValue: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MessageBanner: View {
    let text: String
    let systemImage: String
    let tint: Color
    var reveal: URL?
    /// A button that puts the whole text on the clipboard (crash reports, to send on).
    var copyable = false
    let dismiss: () -> Void
    @State private var copied = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(text)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            if let reveal {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([reveal]) }
                    .buttonStyle(.themeLink)
            }
            if copyable {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.plain)
                .foregroundStyle(copied ? tint : Theme.textDim)
                .help(copied ? "Copied" : "Copy")
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textDim)
            .help("Dismiss")
        }
        .padding(.vertical, 12)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .overlay(alignment: .leading) { tint.frame(width: 3).padding(.vertical, 10) }
        .glassPanel(cornerRadius: 14)
    }
}
