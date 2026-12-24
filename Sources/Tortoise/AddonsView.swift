import AppKit
import SwiftUI
import TortoiseCore
import UniformTypeIdentifiers

struct AddonsView: View {
    enum Tab: Hashable { case installed, favorites, browse }

    /// What a git URL is asked for: to install that addon, or to keep it in Favorites.
    enum GitURLPurpose: String, Identifiable {
        case install, favorite
        var id: String { rawValue }
    }

    @Environment(LauncherModel.self) private var model
    @State private var tab: Tab = .installed
    @State private var search = ""
    @State private var gitURL: GitURLPurpose?
    @State private var showRepos = false
    @State private var removing: InstalledAddon?
    @State private var info: CatalogAddon?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader("Addons") {
                if tab == .installed {
                    Button(model.addonBusy ? "Checking…" : "Check Updates") {
                        Task { await model.checkAddonUpdates() }
                    }
                    .disabled(model.addonBusy || !model.gitAvailable || model.clientFolder == nil)
                    if !model.addonUpdates.isEmpty {
                        Button("Update All (\(model.addonUpdates.count))") {
                            Task {
                                for addon in model.installedAddons where model.addonUpdates.contains(addon.id) {
                                    await model.updateAddon(addon)
                                }
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(model.addonBusy)
                    }
                }
                Button("Repositories…") { showRepos = true }
                Button("Install from URL…") { gitURL = .install }
                    .disabled(!model.gitAvailable || model.clientFolder == nil)
            }
            HStack(alignment: .bottom) {
                FantasyTabs(selection: $tab, tabs: [
                    .init(value: .installed, title: "Installed (\(model.installedAddons.count))"),
                    .init(value: .favorites, title: "Favorites (\(model.favoriteAddons.count))"),
                    .init(value: .browse, title: "Browse (\(model.catalogAddons.count))"),
                ])
                Spacer()
                FantasySearchField(text: $search, prompt: "Search addons")
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 8)
            Group {
                if model.clientFolder == nil {
                    ContentUnavailableView {
                        Label("No client folder", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text("Choose your Turtle WoW folder in Settings first.")
                    }
                } else {
                    VStack(spacing: 0) {
                        banners
                        switch tab {
                        case .installed: installedList
                        case .favorites: favoritesList
                        case .browse: browseList
                        }
                    }
                    .glassPanel()
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .navigationTitle("Addons")
        .task {
            await model.loadAddons()
            if model.installedAddons.isEmpty { tab = .browse }
        }
        .sheet(item: $gitURL) { GitURLSheet(purpose: $0) }
        .sheet(isPresented: $showRepos) { CustomReposSheet() }
        .sheet(item: $info) { AddonInfoSheet(entry: $0) }
    }

    // MARK: - Banners

    @ViewBuilder
    private var banners: some View {
        VStack(spacing: 8) {
            if !model.gitAvailable {
                AddonBanner(
                    text: "Five starter addons install without Git. Custom Git links and updates require Apple Command Line Tools.",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: Theme.warning
                ) {}
            }
            if let error = model.addonError {
                AddonBanner(
                    text: error,
                    systemImage: "exclamationmark.triangle.fill",
                    tint: Theme.warning
                ) { model.addonError = nil }
            }
            if let message = model.addonMessage {
                AddonBanner(
                    text: message,
                    systemImage: "info.circle.fill",
                    tint: Theme.accent
                ) { model.addonMessage = nil }
            }
            ForEach(model.addonRepoErrors.keys.sorted(), id: \.self) { repoID in
                if let repoError = model.addonRepoErrors[repoID] {
                    let repoName = model.addonRepos.first { $0.id == repoID }?.name ?? repoID
                    AddonBanner(
                        text: "Repository \"\(repoName)\": \(repoError)",
                        systemImage: "exclamationmark.triangle.fill",
                        tint: Theme.warning
                    ) { model.addonRepoErrors.removeValue(forKey: repoID) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    // MARK: - Installed

    private var filteredInstalled: [InstalledAddon] {
        guard !search.isEmpty else { return model.installedAddons }
        return model.installedAddons.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.folder.localizedCaseInsensitiveContains(search)
        }
    }

    @ViewBuilder
    private var installedList: some View {
        if model.installedAddons.isEmpty {
            ContentUnavailableView {
                Label("No addons yet", systemImage: "puzzlepiece.extension")
            } description: {
                Text("Browse the starter collection or add a custom catalog in Repositories…")
            } actions: {
                Button("Browse Addons") { tab = .browse }
                Button("Install from URL…") { gitURL = .install }
                    .disabled(!model.gitAvailable)
                Button("Repositories…") { showRepos = true }
            }
        } else {
            List(filteredInstalled) { addon in
                InstalledRow(addon: addon, removing: $removing)
                    .listRowSeparatorTint(Theme.rule)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .sheet(item: $removing) { RemoveAddonSheet(addon: $0) }
        }
    }

    // MARK: - Favorites

    private var favoriteItems: [FavoriteItem] {
        model.favoriteAddons
            .map { fav in
                let entry = model.catalogAddons.first { fav.isSame(as: $0) }
                let installed = model.installedAddons.first { fav.isInstalled(as: $0) }
                return FavoriteItem(favorite: fav, entry: entry, installed: installed)
            }
            .filter { search.isEmpty || $0.matches(search) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    @ViewBuilder
    private var favoritesList: some View {
        if model.favoriteAddons.isEmpty {
            ContentUnavailableView {
                Label("No favorites yet", systemImage: "heart")
            } description: {
                Text("Click an addon's heart in Installed or Browse, or add one by its HTTPS git URL.")
            } actions: {
                Button("Add to Favorites from URL…") { gitURL = .favorite }
            }
        } else {
            List(favoriteItems) { item in
                FavoriteRow(item: item) { info = item.entry }
                    .listRowSeparatorTint(Theme.rule)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Browse

    private var filteredCatalog: [CatalogAddon] {
        guard !search.isEmpty else { return model.catalogAddons }
        return model.catalogAddons.filter {
            $0.title.localizedCaseInsensitiveContains(search)
                || $0.name.localizedCaseInsensitiveContains(search)
                || ($0.notes?.localizedCaseInsensitiveContains(search) ?? false)
        }
    }

    @ViewBuilder
    private var browseList: some View {
        if model.catalogAddons.isEmpty {
            if model.addonRepos.isEmpty {
                ContentUnavailableView {
                    Label("No addon repositories configured", systemImage: "books.vertical")
                } description: {
                    Text("Add a custom HTTPS JSON or local JSON addon catalog via Repositories… to browse addons here.")
                } actions: {
                    Button("Repositories…") { showRepos = true }
                }
            } else {
                ContentUnavailableView {
                    Label("No addons found in configured repositories", systemImage: "tray")
                } description: {
                    Text("Enable a repository or refresh catalogs in Repositories…")
                } actions: {
                    Button("Refresh Catalogs") { Task { await model.refreshAddonCatalogs() } }
                    Button("Repositories…") { showRepos = true }
                }
            }
        } else {
            List(filteredCatalog) { entry in
                CatalogRow(entry: entry) { info = entry }
                    .listRowSeparatorTint(Theme.rule)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
    }
}

// MARK: - Rows

private struct InstalledRow: View {
    @Environment(LauncherModel.self) private var model
    let addon: InstalledAddon
    @Binding var removing: InstalledAddon?

    private var isFavorite: Bool {
        model.favoriteAddons.includes(FavoriteAddon(addon))
    }

    private var parsedInterfaces: [String] {
        AddonMetadata.parseInterfaces(addon.interface)
    }

    private var isCompatible: Bool {
        AddonMetadata.isCompatible(interfaces: parsedInterfaces, targetInterfaces: AddonMetadata.defaultTargetInterfaces)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(addon.title)
                        .font(Theme.display(14, weight: 700))
                        .foregroundStyle(Theme.accent)
                    if let version = addon.version {
                        Text(version).foregroundStyle(.secondary)
                    }
                    if !parsedInterfaces.isEmpty {
                        Text(parsedInterfaces.joined(separator: ", "))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isCompatible ? Theme.good : Theme.warning)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background((isCompatible ? Theme.good : Theme.warning).opacity(0.14), in: .capsule)
                    }
                    if model.addonUpdates.contains(addon.id) {
                        Text("Update available")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accentBright)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1)
                            .background(Theme.action.opacity(0.55), in: .capsule)
                            .overlay(Capsule().strokeBorder(Theme.trim, lineWidth: 0.75))
                    }
                }
                if let notes = addon.notes, !notes.isEmpty {
                    Text(notes).lineLimit(2).foregroundStyle(.secondary)
                }
                Text(source).font(.caption).foregroundStyle(.tertiary)
                if !addon.hasToc {
                    Text("There's no \(addon.folder).toc inside, so the game won't load it.")
                        .font(.caption).foregroundStyle(Theme.warning)
                } else if !isCompatible {
                    Text("Made for interface \(parsedInterfaces.joined(separator: ", ")), not 1.12 (11200): it may not work.")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
                if addon.isOctoExclusive {
                    Label(addon.octoExclusiveWarnings.joined(separator: " "), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
            Spacer()
            if model.addonBusy {
                ProgressView().controlSize(.small)
            } else {
                if model.addonUpdates.contains(addon.id) {
                    Button("Update") { Task { await model.updateAddon(addon) } }
                }
                FavoriteButton(isFavorite: isFavorite, title: addon.title) {
                    model.toggleFavorite(FavoriteAddon(addon))
                }
                Menu {
                    Group {
                        Button("Show in Finder") {
                            if let folder = model.clientFolder {
                                let url = folder.appending(path: "Interface/AddOns/\(addon.folder)", directoryHint: .isDirectory)
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                        }
                        Divider()
                        Button("Remove…", role: .destructive) { removing = addon }
                    }
                    .buttonStyle(.automatic)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.vertical, 4)
    }

    private var source: String {
        guard let remote = addon.gitRemote else { return "Folder: \(addon.folder) · Installed manually (no git updates)" }
        let place = remote.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: ".git", with: "")
        let from = "Folder: \(addon.folder) · From \(place)\(addon.gitBranch.map { " (\($0))" } ?? "")"
        return addon.canUpdate ? from : "\(from) · not an allowed https address, so no updates from here"
    }
}

private struct CatalogRow: View {
    @Environment(LauncherModel.self) private var model
    let entry: CatalogAddon
    let showInfo: () -> Void

    private var isInstalled: Bool {
        let fav = FavoriteAddon(entry)
        return model.installedAddons.contains { fav.isInstalled(as: $0) }
    }

    private var isFavorite: Bool {
        model.favoriteAddons.includes(FavoriteAddon(entry))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.title).font(Theme.display(14, weight: 700)).foregroundStyle(Theme.accent)
                    if let version = entry.version { Text(version).foregroundStyle(.secondary) }
                    if entry.isOctoExclusive {
                        Label("OctoWoW-specific", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.warning)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Theme.warning.opacity(0.14), in: .capsule)
                    }
                }
                if let notes = entry.notes { Text(notes).lineLimit(2).foregroundStyle(.secondary) }
                Text(entry.listDetails).font(.caption).foregroundStyle(.tertiary)
                if entry.isOctoExclusive {
                    Text(entry.octoExclusiveWarnings.joined(separator: " "))
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
            Spacer()
            FavoriteButton(isFavorite: isFavorite, title: entry.title) {
                model.toggleFavorite(FavoriteAddon(entry))
            }
            .padding(.top, 5)
            Button(action: showInfo) {
                Image(systemName: "info.circle").font(.system(size: 16))
            }
            .buttonStyle(ThemeLinkButtonStyle())
            .help("About \(entry.title)")
            .accessibilityLabel("About \(entry.title)")
            .padding(.top, 5)
            if isInstalled || model.addonBusy {
                ZStack {
                    Button("Install") {}.hidden().disabled(true).accessibilityHidden(true)
                    if isInstalled {
                        Label("Installed", systemImage: "checkmark").foregroundStyle(Theme.good)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            } else {
                Button("Install") {
                    Task { await model.installAddon(gitURL: entry.git, branch: entry.branch, name: entry.name) }
                }
                .disabled(!model.gitAvailable && StarterAddon.match(entry.git, branch: entry.branch) == nil)
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private extension CatalogAddon {
    var listDetails: String {
        var parts: [String] = []
        if let author = author ?? owner { parts.append("by \(author)") }
        if let updated { parts.append("updated \(updated.formatted(date: .abbreviated, time: .omitted))") }
        if let stars, stars > 0 { parts.append("★ \(stars)") }
        return parts.joined(separator: " · ")
    }
}

private struct FavoriteItem: Identifiable {
    let favorite: FavoriteAddon
    let entry: CatalogAddon?
    let installed: InstalledAddon?

    var id: String { favorite.id }
    var title: String { entry?.title ?? installed?.title ?? favorite.title }
    var version: String? { installed?.version ?? entry?.version }
    var notes: String? { entry?.notes ?? installed?.notes.flatMap { $0.isEmpty ? nil : $0 } }
    var source: String? { favorite.git ?? entry?.git }
    var repository: AddonRepository? { source.flatMap(AddonRepository.init(git:)) }

    func matches(_ search: String) -> Bool {
        [title, favorite.folder, notes, repository?.label].contains { $0?.localizedCaseInsensitiveContains(search) ?? false }
    }
}

private struct FavoriteRow: View {
    @Environment(LauncherModel.self) private var model
    let item: FavoriteItem
    let showInfo: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title).font(Theme.display(14, weight: 700)).foregroundStyle(Theme.accent)
                    if let version = item.version { Text(version).foregroundStyle(.secondary) }
                }
                if let notes = item.notes { Text(notes).lineLimit(2).foregroundStyle(.secondary) }
                Text(details).font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
            FavoriteButton(isFavorite: true, title: item.title) {
                model.toggleFavorite(item.favorite)
            }
            .padding(.top, 5)
            ZStack {
                Image(systemName: "info.circle").font(.system(size: 16)).hidden()
                if item.entry != nil {
                    Button(action: showInfo) {
                        Image(systemName: "info.circle").font(.system(size: 16))
                    }
                    .buttonStyle(ThemeLinkButtonStyle())
                    .help("About \(item.title)")
                    .accessibilityLabel("About \(item.title)")
                } else if let repository = item.repository, let page = repository.page {
                    Link(destination: page) {
                        Image(systemName: "arrow.up.forward.square").font(.system(size: 16))
                    }
                    .buttonStyle(ThemeLinkButtonStyle())
                    .help("Open \(repository.label)")
                    .accessibilityLabel("Open \(repository.label)")
                }
            }
            .padding(.top, 5)
            ZStack {
                Button("Install") {}.hidden().disabled(true).accessibilityHidden(true)
                status
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    @ViewBuilder
    private var status: some View {
        if model.addonBusy {
            ProgressView().controlSize(.small)
        } else if let installed = item.installed {
            if model.addonUpdates.contains(installed.id) {
                Button("Update") { Task { await model.updateAddon(installed) } }
            } else {
                Label("Installed", systemImage: "checkmark").foregroundStyle(Theme.good)
            }
        } else if let gitURL = item.source {
            Button("Install") {
                Task {
                    await model.installAddon(
                        gitURL: gitURL,
                        branch: item.favorite.branch ?? item.entry?.branch,
                        name: item.favorite.folder ?? item.entry?.name
                    )
                }
            }
            .disabled(!model.gitAvailable && StarterAddon.match(gitURL, branch: item.favorite.branch ?? item.entry?.branch) == nil)
        }
    }

    private var details: String {
        if let entry = item.entry { return entry.listDetails }
        if let source = item.source {
            let place = item.repository?.label ?? source
            return "From \(place)\(item.favorite.branch.map { " (\($0))" } ?? "")"
        }
        return item.installed == nil
            ? "Not installed: it was installed manually, so Tortoise can't install it"
            : "Installed manually: no git updates from here"
    }
}

private struct FavoriteButton: View {
    let isFavorite: Bool
    let title: String
    var size: CGFloat = 16
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isFavorite {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.actionBright)
                } else {
                    Image(systemName: "heart")
                }
            }
            .font(.system(size: size))
        }
        .buttonStyle(ThemeLinkButtonStyle())
        .help(isFavorite ? "Remove \(title) from Favorites" : "Add \(title) to Favorites")
        .accessibilityLabel(isFavorite ? "Remove \(title) from Favorites" : "Add \(title) to Favorites")
    }
}

// MARK: - Sheets

private struct AddonInfoSheet: View {
    @Environment(LauncherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let entry: CatalogAddon
    @State private var readme: AddonReadme??

    private var isInstalled: Bool {
        let fav = FavoriteAddon(entry)
        return model.installedAddons.contains { fav.isInstalled(as: $0) }
    }

    private var isFavorite: Bool {
        model.favoriteAddons.includes(FavoriteAddon(entry))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            RowRule()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if entry.isOctoExclusive {
                        AddonBanner(
                            text: entry.octoExclusiveWarnings.joined(separator: " "),
                            systemImage: "exclamationmark.triangle.fill",
                            tint: Theme.warning
                        ) {}
                    }
                    if let notes = entry.notes {
                        Text(notes)
                            .font(.body)
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                    }
                    details
                    readmeSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            RowRule()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
        }
        .frame(width: 620, height: 640)
        .background { NebulaBackground(dimmed: true) }
        .buttonStyle(.glass)
        .tint(Theme.accentMid)
        .task {
            if let repo = entry.repository {
                readme = .some(try? await AddonReadmes.fetch(for: repo, branch: entry.branch))
            } else {
                readme = .some(nil)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            IconSlot(systemImage: "puzzlepiece.extension.fill", tint: Theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.title)
                        .font(Theme.display(24))
                        .foregroundStyle(Theme.heading)
                        .lineLimit(2)
                    if let version = entry.version {
                        Text(version).font(Theme.display(15)).foregroundStyle(Theme.textDim)
                    }
                }
                Text(byline)
                    .font(.callout)
                    .foregroundStyle(Theme.textDim)
            }
            Spacer(minLength: 0)
            FavoriteButton(isFavorite: isFavorite, title: entry.title, size: 20) {
                model.toggleFavorite(FavoriteAddon(entry))
            }
        }
    }

    private var byline: String {
        var parts: [String] = []
        if let author = entry.author { parts.append("by \(author)") }
        if let owner = entry.owner, owner.caseInsensitiveCompare(entry.author ?? "") != .orderedSame {
            parts.append("published by \(owner)")
        }
        if let category = entry.category { parts.append(category) }
        return parts.joined(separator: " · ")
    }

    private var details: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
            row("Folder", entry.name)
            GridRow {
                InfoKey("Made for")
                if entry.madeForThisClient {
                    Text("1.12 (Interface \(entry.interface ?? "11200"))")
                } else {
                    Label("Interface \(entry.interface ?? "?"), not 1.12: it may not work", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                }
            }
            if let repository = entry.repository, let page = repository.page {
                GridRow {
                    InfoKey("Repository")
                    Link(repository.label, destination: page)
                        .buttonStyle(ThemeLinkButtonStyle())
                }
            }
            if let branch = entry.branch { row("Branch", branch) }
            if let updated = entry.updated { row("Updated", updated.formatted(date: .long, time: .omitted)) }
            if let stars = entry.stars { row("Stars", "★ \(stars)") }
            if !entry.dependencies.isEmpty { row("Needs", entry.dependencies.joined(separator: ", ")) }
            if !entry.optionalDependencies.isEmpty { row("Works with", entry.optionalDependencies.joined(separator: ", ")) }
            if !entry.savedVariables.isEmpty { row("Saves", entry.savedVariables.joined(separator: ", ")) }
            if let website = entry.website {
                GridRow {
                    InfoKey("Website")
                    Link(website.host() ?? website.absoluteString, destination: website)
                        .buttonStyle(ThemeLinkButtonStyle())
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 14)
    }

    private func row(_ key: String, _ value: String) -> some View {
        GridRow {
            InfoKey(key)
            Text(value)
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var readmeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelTitle("README")
            switch readme {
            case nil:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading from \(entry.repository?.label ?? "the repository")…").foregroundStyle(Theme.textDim)
                }
            case .some(nil):
                Text("There's no README to show; the repository's page may say more.")
                    .foregroundStyle(Theme.textDim)
            case .some(let readme?):
                if let image = readme.image {
                    AsyncImage(url: image) { phase in
                        if let picture = phase.image {
                            picture
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 240)
                                .clipShape(.rect(cornerRadius: 10))
                        }
                    }
                }
                Text(readme.markdown ? Self.styled(readme.text) : AttributedString(readme.text))
                    .font(readme.markdown ? .body : .system(.callout, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static func styled(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let page = entry.repository?.page {
                Link(destination: page) { Label("Open the Repository", systemImage: "arrow.up.forward.square") }
                    .buttonStyle(ThemeLinkButtonStyle())
            }
            Spacer()
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
            if isInstalled {
                Label("Installed", systemImage: "checkmark").foregroundStyle(Theme.good)
            } else if model.addonBusy {
                ProgressView().controlSize(.small)
            } else {
                Button("Install") {
                    Task { await model.installAddon(gitURL: entry.git, branch: entry.branch, name: entry.name) }
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.gitAvailable && StarterAddon.match(entry.git, branch: entry.branch) == nil)
            }
        }
    }
}

private struct InfoKey: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Theme.display(14))
            .foregroundStyle(Theme.textDim)
            .gridColumnAlignment(.trailing)
    }
}

private struct RemoveAddonSheet: View {
    @Environment(LauncherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let addon: InstalledAddon
    @State private var settings: [String]?
    @State private var removeSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Remove \(addon.title)?")
                .font(Theme.display(19, weight: 800))
                .foregroundStyle(Theme.heading)
            Text("Its folder goes to the Trash, so you can restore it if needed.")
                .foregroundStyle(Theme.text)
            Toggle(isOn: $removeSettings) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Also remove its SavedVariables")
                    Text(settingsDetail).font(.callout).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(!canRemoveSettings)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) {
                    model.removeAddon(addon, removeSettings: removeSettings && canRemoveSettings)
                    dismiss()
                } label: {
                    Text("Remove").foregroundStyle(Theme.danger)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .buttonStyle(.glass)
        .padding(20)
        .frame(width: 440)
        .background { NebulaBackground(dimmed: true) }
        .task {
            guard let folder = model.clientFolder else {
                settings = []
                return
            }
            settings = await Task.detached {
                Addons.savedSettings(of: addon, in: folder)
            }.value
        }
    }

    private var playing: Bool {
        if case .playing = model.activity { true } else { false }
    }

    private var canRemoveSettings: Bool { !playing && !(settings ?? []).isEmpty }

    private var settingsDetail: String {
        guard let settings else { return "Looking in WTF…" }
        if settings.isEmpty { return "It has none in WTF." }
        if playing { return "Close the game first: it saves them again when you log out." }
        let characters = Set(settings.compactMap(Self.character(of:))).count
        var places: [String] = []
        if settings.contains(where: { Self.character(of: $0) == nil }) { places.append("account-wide") }
        if characters > 0 { places.append(characters == 1 ? "for 1 character" : "for \(characters) characters") }
        return "Its SavedVariables in WTF, \(places.joined(separator: " and ")). They go to the Trash too."
    }

    private static func character(of path: String) -> String? {
        let parts = path.split(separator: "/")
        return parts.count >= 7 ? "\(parts[3])/\(parts[4])" : nil
    }
}

private struct GitURLSheet: View {
    @Environment(LauncherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let purpose: AddonsView.GitURLPurpose
    @State private var url = ""
    @State private var branch = ""

    private var validatedFavorite: FavoriteAddon? {
        let trimmedBranch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        return FavoriteAddon(gitURL: url, branch: trimmedBranch.isEmpty ? nil : trimmedBranch)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(purpose == .install ? "Install an addon from git" : "Add an addon to Favorites")
                .font(Theme.display(19, weight: 800))
                .foregroundStyle(Theme.heading)
            Form {
                TextField("Repository", text: $url, prompt: Text("https://github.com/owner/addon.git"))
                TextField("Branch", text: $branch, prompt: Text("the repository's default"))
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Text(purpose == .install
                 ? "The repository needs a .toc file at its top level; its name becomes the addon's folder. HTTPS URLs only."
                 : "It waits in Favorites, not installed, until you install it from there.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if purpose == .install {
                    Button("Add to Favorites") {
                        if let fav = validatedFavorite {
                            model.toggleFavorite(fav)
                        }
                        dismiss()
                    }
                    .disabled(validatedFavorite == nil)
                }
                Button(purpose == .install ? "Install" : "Add to Favorites") {
                    let trimmedBranch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
                    let resolvedBranch = trimmedBranch.isEmpty ? nil : trimmedBranch
                    switch purpose {
                    case .install:
                        Task { await model.installAddon(gitURL: url, branch: resolvedBranch) }
                    case .favorite:
                        if let fav = validatedFavorite {
                            model.toggleFavorite(fav)
                        }
                    }
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(validatedFavorite == nil)
            }
        }
        .buttonStyle(.glass)
        .padding(20)
        .frame(width: 500)
        .background { NebulaBackground(dimmed: true) }
    }
}

private struct CustomReposSheet: View {
    @Environment(LauncherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var urlString = ""

    private var parsedHTTPSURL: URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), OctoIsolation.isAllowedHTTPSDownload(url) else {
            return nil
        }
        return url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Addon Repositories")
                    .font(Theme.display(19, weight: 800))
                    .foregroundStyle(Theme.heading)
                Spacer()
                Button("Refresh Catalogs") {
                    Task { await model.refreshAddonCatalogs() }
                }
                .disabled(model.addonRepos.isEmpty)
            }

            if model.addonRepos.isEmpty {
                Text("No custom repositories configured. Add an HTTPS JSON catalog URL or pick a local .json catalog file.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                List(model.addonRepos) { repo in
                    HStack(spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { repo.isEnabled },
                            set: { model.toggleAddonRepo(id: repo.id, enabled: $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repo.name)
                                    .font(Theme.display(14, weight: 700))
                                    .foregroundStyle(Theme.accent)
                                Text(repo.url.absoluteString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if let err = model.addonRepoErrors[repo.id] {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(Theme.warning)
                                }
                            }
                        }
                        .toggleStyle(.switch)
                        Spacer()
                        Button(role: .destructive) {
                            model.removeAddonRepo(id: repo.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove repository")
                    }
                    .listRowSeparatorTint(Theme.rule)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(height: 180)
                .glassPanel(cornerRadius: 12)
            }

            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("My Addon Catalog"))
                    TextField("HTTPS JSON URL", text: $urlString, prompt: Text("https://example.com/addons.json"))
                } header: {
                    PanelTitle("Add Custom Repository")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(height: 140)

            HStack {
                Button("Pick Local JSON…") { pickLocalCatalog() }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add HTTPS Repo") {
                    guard let url = parsedHTTPSURL else { return }
                    model.addAddonRepo(name: name, url: url)
                    name = ""
                    urlString = ""
                }
                .buttonStyle(.glassProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsedHTTPSURL == nil)
            }
        }
        .buttonStyle(.glass)
        .padding(20)
        .frame(width: 560)
        .background { NebulaBackground(dimmed: true) }
    }

    private func pickLocalCatalog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let repoName = trimmed.isEmpty ? url.deletingPathExtension().lastPathComponent : trimmed
        model.addAddonRepo(name: repoName, url: url)
        name = ""
    }
}

private struct AddonBanner: View {
    let text: String
    let systemImage: String
    let tint: Color
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(text)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textDim)
            .help("Dismiss")
        }
        .font(.callout)
        .padding(10)
        .glassPanel(cornerRadius: 12)
    }
}
