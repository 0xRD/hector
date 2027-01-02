import HectorCore
import SwiftUI

extension PersistenceItem.Category {
    var symbol: String {
        switch self {
        case .launchAgent: "person.badge.clock"
        case .launchDaemon: "gearshape.2"
        case .loginItem: "person.crop.circle.badge.checkmark"
        case .backgroundTask: "clock.arrow.circlepath"
        case .cronJob: "calendar.badge.clock"
        case .periodicScript: "calendar"
        case .atJob: "alarm"
        case .loginHook: "arrow.right.to.line.circle"
        case .shellStartup: "terminal"
        case .sshKey: "key"
        case .sudoRule: "lock.open"
        case .pamService: "person.badge.key"
        case .authorizationPlugin: "lock.shield"
        case .systemExtension: "puzzlepiece.extension"
        case .kernelExtension: "cpu"
        case .configurationProfile: "doc.badge.gearshape"
        case .browserExtension: "safari"
        case .other: "questionmark.folder"
        }
    }
}

extension PersistenceItem.Scope {
    var label: String {
        switch self {
        case .user: "User"
        case .system: "System"
        case .apple: "Apple"
        }
    }
}

/// Everything configured to start automatically, in the spirit of KnockKnock.
struct PersistenceView: View {
    @Environment(SecurityController.self) private var security
    @Environment(WindowState.self) private var state

    var body: some View {
        @Bindable var state = state
        let items = visibleItems
        VStack(spacing: 0) {
            header(items)
            if security.persistence == nil {
                EmptyStateView(security.isScanningPersistence ? "Hector is looking around…" : "Not scanned yet",
                               systemImage: "magnifyingglass",
                               message: "Launch agents and daemons, login items, cron jobs, extensions and profiles. Hector only reads them; nothing is ever run.") {
                    if !security.isScanningPersistence {
                        Button("Scan") { Task { await security.scanPersistence() } }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .canvasBackground()
            } else if items.isEmpty && state.persistenceToReviewOnly && state.search.isEmpty {
                EmptyStateView("Nothing needs a look", systemImage: "checkmark.shield",
                               message: "No item has a warning. Turn off “Worth a Look” to see them all.", tint: .hectorOK)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .canvasBackground()
            } else if items.isEmpty {
                EmptyStateView("Nothing matches", systemImage: "sparkle.magnifyingglass",
                               message: "No item matches “\(state.search)”.", tint: .hectorNeutral)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .canvasBackground()
            } else {
                list(items)
            }
            ScreenFooter(command: "hector persistence", facts: footerFacts)
        }
        .fillsSplitPane()
        .inspector(isPresented: $state.showPersistenceDetails) {
            PersistenceDetailView(security: security, item: selectedItem)
                .fillsSplitPane()
                .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
        }
        .onChange(of: security.includeAppleItems) { Task { await security.scanPersistence() } }
        .task {
            if security.persistence == nil { await security.scanPersistence() }
        }
    }

    private func header(_ items: [PersistenceItem]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ScreenHeadline(headline, subtitle: summary) { controls(items) }
            ForEach(sourceNotes, id: \.self) { note in
                Banner(note.title, message: note.message, kind: note.kind)
                    .padding(.horizontal, Spacing.xl)
            }
            refusedBanner
        }
        .padding(.bottom, sourceNotes.isEmpty && refusedFolders.isEmpty ? 0 : Spacing.sm)
        .background(Color.surfaceCanvas)
    }

    /// What the list shows, then what is needed now and then, and Rescan.
    @ViewBuilder
    private func controls(_ items: [PersistenceItem]) -> some View {
        @Bindable var security = security
        @Bindable var state = state
        Toggle("Worth a Look", isOn: $state.persistenceToReviewOnly)
            .toggleStyle(.checkbox)
            .help("Show only the items with a warning")
        Toggle("Apple", isOn: $security.includeAppleItems)
            .toggleStyle(.checkbox)
            .help("Show Apple's own launch items and extensions")
        checkAllButton(items)
        if security.rootDetailsHidden {
            Button("Show Root's Details…") { Task { await security.scanPersistence(askingForRootDetails: true) } }
                .disabled(security.isScanningPersistence)
                .help("Asks for an administrator's password, then shows what root's cron jobs, login hooks and SSH keys say. They are hidden again after five minutes.")
        }
        if !security.newPersistenceItems.isEmpty || !security.changedPersistenceItems.isEmpty {
            Button("Mark as Seen") { security.markPersistenceAsSeen() }
                .help("Removes the “New” and “Changed” labels")
        }
        Button {
            Task { await security.scanPersistence() }
        } label: {
            Label("Rescan", systemImage: "arrow.clockwise")
        }
        .disabled(security.isScanningPersistence)
        .keyboardShortcut("r", modifiers: .command)
        .help("Read again what starts by itself (⌘R)")
    }

    @ViewBuilder
    private func checkAllButton(_ items: [PersistenceItem]) -> some View {
        if security.isCheckingAll {
            Button("Stop VirusTotal") { security.cancelVirusTotal() }
        } else {
            Button {
                security.checkAllVirusTotal(paths: items.filter { $0.scope != .apple }.compactMap(SecurityController.codePath(of:)))
            } label: {
                Label("VirusTotal", systemImage: "shield.lefthalf.filled")
            }
            .disabled(!security.hasAPIKey)
            .help(security.hasAPIKey ? "Look up every third-party item (hashes only, 4 per minute)"
                                     : "Add your VirusTotal API key in Settings (⌘,) first")
        }
    }

    private func list(_ items: [PersistenceItem]) -> some View {
        @Bindable var state = state
        let categories = PersistenceItem.Category.allCases.filter { category in items.contains { $0.category == category } }
        return List(selection: $state.selectedPersistenceItem) {
            ForEach(categories, id: \.self) { category in
                Section {
                    ForEach(items.filter { $0.category == category }) { item in
                        PersistenceRow(security: security, item: item).tag(item.id)
                    }
                } header: {
                    SectionHeader(category.title, systemImage: category.symbol, style: .eyebrow)
                        .canvasSectionHeader(bottom: 6.5)
                }
            }
            if let note = cronCoverageNote(security.persistence?.items ?? []) {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .canvasBackground()
    }

    /// An empty category has no section, and without root only some crontabs can be read: says
    /// what was covered, so a missing section does not read as "no cron jobs on this Mac".
    private func cronCoverageNote(_ items: [PersistenceItem]) -> String? {
        guard state.search.isEmpty, let report = security.persistence, !report.ranAsRoot, !security.persistenceThroughHelper else { return nil }
        let found = items.contains { $0.category == .cronJob } ? "" : "No cron jobs in your crontab or /etc/crontab. "
        return found + "Without the helper, the crontabs, SSH keys and shell startup files of root and other users, sudoers and root's login hooks are not read."
    }

    private var visibleItems: [PersistenceItem] {
        let items = (security.persistence?.items ?? []).filter { !state.persistenceToReviewOnly || !$0.notes.isEmpty }
        let query = state.search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return items }
        return items.filter { item in
            [item.label, item.executablePath ?? "", item.configurationPath ?? "", item.teamIdentifier ?? "",
             item.owningBundleIdentifier ?? "", item.category.title]
                .contains { $0.lowercased().contains(query) }
        }
    }

    private var selectedItem: PersistenceItem? {
        guard let id = state.selectedPersistenceItem else { return nil }
        return security.persistence?.items.first { $0.id == id }
    }

    private struct SourceNote: Hashable {
        var title: String
        var message: String
        var kind: StatusKind
    }

    /// One banner for everything that waits on the helper, however many sources say so: after
    /// an update of the app every root-only source does, until the helper is updated too.
    private var sourceNotes: [SourceNote] {
        var notes: [SourceNote] = []
        var waiting: [String] = []
        for source in security.persistence?.sources ?? [] {
            for note in source.notes {
                if note.contains("need the helper") || note.hasPrefix("needs the helper") {
                    if !waiting.contains(source.name) { waiting.append(source.name) }
                } else {
                    notes.append(SourceNote(title: source.name, message: note, kind: .warning))
                }
            }
        }
        if let issue = security.persistenceHelperIssue {
            let missing = waiting.isEmpty ? "" : " Not read in full until then: \(waiting.joined(separator: ", "))."
            notes.insert(SourceNote(title: "The helper did not answer everything",
                                    message: "\(issue)\(missing)", kind: .warning), at: 0)
        } else if !waiting.isEmpty {
            notes.insert(SourceNote(title: "Some places need the helper",
                                    message: "Not read in full: \(waiting.joined(separator: ", ")). Only root can read them: install the helper from Settings.",
                                    kind: .info), at: 0)
        }
        return notes
    }

    private var refusedFolders: [RefusedFolder] { security.persistence?.refusedFolders ?? [] }

    /// Folders macOS keeps closed, with a way to allow each of them and nothing else.
    @ViewBuilder
    private var refusedBanner: some View {
        let folders = refusedFolders
        if !folders.isEmpty {
            let owners = folders.map(\.owner).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            let paths = folders.prefix(8).map { ($0.path as NSString).abbreviatingWithTildeInPath }
            let more = folders.count > paths.count ? "\nand \(folders.count - paths.count) more" : ""
            let advice = folders.contains(where: security.stillClosedFolders.contains)
                ? "Choosing the folder was not enough. \(FolderAccess.current.advice(for: "Hector"))"
                : "Allow… opens a panel on the folder: confirm there, and Hector can read that folder only. Full Disk Access is not needed."
            Banner("Extensions not read: \(owners.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))))",
                   message: "macOS keeps these folders closed. \(advice)\n\(paths.joined(separator: "\n"))\(more)",
                   kind: .info, systemImage: "folder.badge.questionmark") {
                allowMenu(folders)
            }
            .padding(.horizontal, Spacing.xl)
        }
    }

    private func allowMenu(_ folders: [RefusedFolder]) -> some View {
        Menu("Allow…") {
            ForEach(folders, id: \.self) { folder in
                let isOnlyOne = folders.filter { $0.owner == folder.owner }.count == 1
                Button(isOnlyOne ? "\(folder.owner)…" : "\(folder.owner): \((folder.path as NSString).abbreviatingWithTildeInPath)…") {
                    Task { await security.allowFolders([folder]) }
                }
            }
            if folders.count > 1 {
                Divider()
                Button("All, One After the Other…") { Task { await security.allowFolders(folders) } }
            }
            if let url = FolderAccess.current.settingsURL {
                Divider()
                Button("Open Files & Folders Settings…") { NSWorkspace.shared.open(url) }
            }
        }
        .fixedSize()
        .disabled(security.isScanningPersistence)
        .help("Choose which browser's folder Hector may read")
    }

    private var headline: String {
        guard security.persistence != nil else { return "What starts by itself" }
        switch security.persistenceToReview {
        case 0 where !refusedFolders.isEmpty: return "Nothing needs a look, as far as Hector can see"
        case 0: return "Nothing here needs a look"
        case 1: return "1 item is worth a look"
        case let count: return "\(count) items are worth a look"
        }
    }

    private var summary: String {
        guard let items = security.persistence?.items else { return "Launch agents and daemons, login items, extensions and more." }
        let unsigned = items.compactMap { security.signature(of: SecurityController.codePath(of: $0)) }
            .filter(\.trustLevel.isConcerning).count
        let count = items.count == 1 ? "1 item starts by itself" : "\(items.count) items start by themselves"
        return [count, unsigned > 0 ? "\(unsigned) unsigned or ad hoc" : nil,
                security.includeAppleItems ? nil : "Apple's own are hidden"].compactMap { $0 }.joined(separator: " · ")
    }

    private var footerFacts: [FooterFact] {
        guard let report = security.persistence else { return [] }
        return [FooterFact(security.persistenceThroughHelper || report.ranAsRoot ? "every user, through the helper" : "what your account can read"),
                FooterFact("scanned at \(Display.time(report.scannedAt))")]
    }
}

private struct PersistenceRow: View {
    let security: SecurityController
    let item: PersistenceItem

    var body: some View {
        let path = SecurityController.codePath(of: item)
        HStack(spacing: 10) {
            PathIcon(path: item.owningBundlePath ?? path, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    // Cut in the middle: labels often start alike (com.example.…).
                    Text(item.label).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    if item.isDisabled == true {
                        Text("Disabled").font(.caption2).foregroundStyle(.secondary)
                    }
                    if item.isInert {
                        Text("Inert").font(.caption2).foregroundStyle(.secondary)
                    }
                    if OwnHelper.isOwnHelper(item) {
                        let verdict = OwnHelper.verdict()
                        StatusPill("Hector", kind: verdict.isExpected ? .ok : .warning, showsIcon: false, size: .small)
                            .help(verdict.text)
                    }
                    if !item.notes.isEmpty {
                        WarningMark(item.notes, id: "persistence-warning:\(item.id)")
                    }
                }
                HStack(spacing: 6) {
                    // Beside the path, so it does not take the room of the name.
                    if security.newPersistenceItems.contains(item.id) {
                        StatusPill("New", kind: .info, showsIcon: false, size: .small)
                            .help("Appeared since an earlier scan")
                    } else if let changes = security.changedPersistenceItems[item.id] {
                        StatusPill("Changed", kind: .warning, showsIcon: false, size: .small)
                            .help("Since an earlier scan, it \(changes.joined(separator: ", and "))")
                    }
                    Text(path ?? item.configurationPath ?? "–")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            // Never wider than its share, so the columns stay aligned whatever the badges.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text(item.scope.label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
            SignatureBadge(security: security, path: path).frame(width: 104, alignment: .leading)
            VirusTotalBadge(security: security, path: path).frame(width: 64, alignment: .leading)
        }
        .padding(.vertical, 2)
        // Present, but launchd ignores it: keep it visible without drawing the eye.
        .opacity(item.isInert ? 0.5 : 1)
    }
}

struct PersistenceDetailView: View {
    let security: SecurityController
    let item: PersistenceItem?

    var body: some View {
        if let item {
            InspectorScrollView {
                content(item)
            }
        } else {
            EmptyStateView("No item selected", systemImage: "list.bullet.rectangle",
                           message: "Pick an item to see what it runs and who signed it.", compact: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func content(_ item: PersistenceItem) -> some View {
        let path = SecurityController.codePath(of: item)
        VStack(alignment: .leading, spacing: Spacing.lg) {
            HStack(alignment: .top, spacing: Spacing.md) {
                PathIcon(path: item.owningBundlePath ?? path, size: 40)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SectionHeader(item.category.title, style: .eyebrow)
                    Text(item.label).font(Font.sectionTitle).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    StatusPill("\(item.scope.label) item", kind: item.scope == .user ? .info : .neutral, showsIcon: false, size: .small)
                }
            }

            if let inert = item.details["inert"] {
                Banner("Inert: \(inert). Safe to leave or delete.", kind: .info)
            }
            if OwnHelper.isOwnHelper(item) {
                let verdict = OwnHelper.verdict()
                Banner(verdict.text, kind: verdict.isExpected ? .info : .warning)
            }
            if let launcher = item.details["launcher"] {
                Banner("Started through \(launcher); the signature shown is the app it opens.", kind: .info)
            }
            if let changes = security.changedPersistenceItems[item.id] {
                Banner("Changed since an earlier scan", message: "It \(changes.joined(separator: ", and ")).", kind: .warning)
            }
            ForEach(item.notes, id: \.self) { note in
                Banner(note, kind: .warning)
            }

            Card {
                SectionHeader("Details", systemImage: "list.bullet.rectangle", style: .eyebrow)
                if let path { DetailRow("Runs") { pathText(path) } }
                if let configuration = item.configurationPath { DetailRow("Declared in") { pathText(configuration) } }
                if item.arguments.count > 1 {
                    DetailRow("Arguments", value: item.arguments.dropFirst().joined(separator: " "), monospaced: true)
                }
                if let runAtLoad = item.runAtLoad { DetailRow("Run at load", value: runAtLoad ? "Yes" : "No") }
                if let keepAlive = item.keepAlive { DetailRow("Keep alive", value: keepAlive ? "Yes" : "No") }
                if let disabled = item.isDisabled { DetailRow("Enabled", value: disabled ? "No" : "Yes") }
                if let bundle = item.owningBundleIdentifier { DetailRow("App", value: bundle) }
                if let modified = item.modifiedAt {
                    DetailRow("Modified", value: Display.dateTime(modified))
                }
                ForEach(item.details.keys.sorted().filter { $0 != "inert" }, id: \.self) { key in
                    DetailRow(key.capitalized, value: item.details[key] ?? "")
                }
            }

            if let path {
                CodeDetailsSection(security: security, path: path)
                HStack {
                    Button("Reveal in Finder") { revealInFinder(path) }
                    Button("Copy path") { copyToPasteboard(path) }
                }
            }
        }
    }

    private func pathText(_ path: String) -> some View {
        Text(path).font(.system(.callout, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
