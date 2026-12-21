import HectorCore
import SwiftUI

/// The tabs of the Blocklists screen.
enum BlocklistTab: String, CaseIterable, Identifiable {
    case inForce, lists, countries, rules

    var id: Self { self }

    var title: String {
        switch self {
        case .inForce: "In force"
        case .lists: "Lists"
        case .countries: "Countries"
        case .rules: "My rules"
        }
    }
}

/// The Blocklists screen: what is blocked right now, then one tab per way of blocking. Pending
/// changes wait in the footer, the same on every tab.
struct BlocklistView: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            BlocklistHeadline()
            VStack(alignment: .leading, spacing: Spacing.md) {
                HelperNotice()
                // While changes wait, the footer's bar says what went wrong with them.
                if blocking.pendingChanges == 0, let error = blocking.lastError {
                    Banner("Hector could not finish that", message: error, kind: .danger)
                }
                Picker("Blocklists", selection: $state.blocklistTab) {
                    ForEach(BlocklistTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
                tab
                    .padding(.horizontal, Spacing.xl)
                    // Room for the shadow of the first card, which the scroll view would clip.
                    .padding(.top, Spacing.xs)
                    .padding(.bottom, Spacing.xl)
                    .frame(maxWidth: 1100, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A new tab starts at its top, not where the previous one was scrolled to.
            .id(state.blocklistTab)
            ScreenFooter(command: "hector helper status", facts: facts)
        }
        .fillsSplitPane()
        .canvasBackground()
        .searchable(text: $state.search, placement: .toolbar, prompt: "Name, address or country")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if blocking.canRefreshLists {
                    Button("Update Lists") { Task { await blocking.refreshHostsLists() } }
                        .disabled(blocking.isWorking)
                        .help("Download the subscribed lists again. macOS may ask for an administrator password.")
                }
            }
        }
        .task {
            #if DEBUG
            if let tab = DebugSnapshot.blocklistTab { state.blocklistTab = tab }
            #endif
            await blocking.refresh()
        }
    }

    private var facts: [FooterFact] {
        guard let status = blocking.helperStatus else { return [] }
        return [FooterFact("pf + /etc/hosts", help: "Addresses and countries go to pf (the macOS firewall), domains to /etc/hosts."),
                FooterFact("helper \(status.version)")]
    }

    @ViewBuilder
    private var tab: some View {
        switch state.blocklistTab {
        case .inForce: InForceTab()
        case .lists: ListsTab()
        case .countries: CountriesTab()
        case .rules: RulesTab()
        }
    }
}

/// The verdict of the screen, with the helper's menu.
private struct BlocklistHeadline: View {
    @Environment(BlockingController.self) private var blocking

    var body: some View {
        ScreenHeadline(title, subtitle: subtitle) {
            HStack(spacing: Spacing.sm) {
                if blocking.isWorking { ProgressView().controlSize(.small) }
                HelperMenu()
            }
        }
    }

    private var title: String {
        switch blocking.helper {
        case .checking: "Checking what is blocked…"
        case .notInstalled: "Nothing is blocked yet"
        case .unreachable: "Hector cannot tell what is blocked"
        case .ready:
            if blocking.isEnforcing {
                "Blocking \(blocking.enforcedVolume.map { $0.replacingOccurrences(of: " · ", with: " and ") } ?? blocking.enforcedSummary ?? "")"
            } else {
                "Nothing is blocked yet"
            }
        }
    }

    private var subtitle: String {
        guard blocking.isEnforcing, let date = blocking.helperStatus?.appliedAt else {
            return "What you block here applies to every app on this Mac."
        }
        return "For every app on this Mac · applied \(Display.relative(date))"
    }
}

// MARK: - Pending changes

/// Shown while the draft differs from what pf enforces.
struct PendingBar: View {
    @Environment(BlockingController.self) private var blocking
    /// Actions under the text, for the narrow details panel.
    var compact = false

    var body: some View {
        Banner(
            blocking.pendingChanges == 1 ? "1 pending change" : "\(blocking.pendingChanges) pending changes",
            message: "Nothing changes until you apply: pf reloads its tables and /etc/hosts is rewritten.",
            kind: .warning,
            systemImage: "clock.badge.exclamationmark",
            actionsBelow: compact
        ) {
            Button("Discard") { blocking.discard() }
                .disabled(blocking.isWorking)
            if blocking.isHelperReady {
                Button("Apply to pf") { Task { await blocking.apply() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(blocking.isWorking)
                    .help("Send the blocklist to the helper, which enforces it with pf")
            } else {
                Button("Install Helper…") { Task { await blocking.installHelper() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(blocking.isWorking)
            }
        }
    }
}

extension BlockingController {
    /// The first two pending changes in words, and how many more: "Block Russia and allow example.com".
    var changesSummary: String {
        let changes = changes
        let named = changes.prefix(2).enumerated().map { index, change in
            index == 0 ? change.text : change.text.prefix(1).lowercased() + change.text.dropFirst()
        }
        let rest = changes.count - named.count
        return Display.list(named + (rest > 0 ? ["\(rest) more"] : []))
    }
}

extension BlocklistChange {
    /// "Block Russia", "Stop blocking ads.example.net", "Allow example.com".
    var text: String {
        switch self {
        case .block(let subject): "Block \(subject.name)"
        case .unblock(let subject): "Stop blocking \(subject.name)"
        case .editSwitchedOffRule(let target): "Edit the switched-off rule \(target)"
        case .allow(let domain): "Allow \(domain)"
        case .disallow(let domain): "Stop allowing \(domain)"
        }
    }
}

extension BlocklistChange.Subject {
    var name: String {
        switch self {
        case .rule(let target): target.description
        case .list(let id): HostsListCatalog.source(id)?.name ?? id
        case .country(let code): Countries.name(code)
        }
    }
}
