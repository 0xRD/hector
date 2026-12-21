import HectorCore
import SwiftUI

/// Everything that is blocked, whatever the way: hosts lists, countries and personal rules in one
/// table. What is not applied yet is there too, and says so.
struct InForceTab: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(ConnectionMonitor.self) private var monitor
    @Environment(WindowState.self) private var state

    var body: some View {
        let entries = blocking.blockedEntries
        let search = BlocklistSearch(state.search)
        let shown = entries.filter { matches($0, search) }
        VStack(alignment: .leading, spacing: Spacing.lg) {
            if entries.isEmpty {
                Card {
                    EmptyStateView(
                        "Nothing is blocked yet",
                        systemImage: "nosign",
                        message: "Subscribe to a list, block a country, or add a rule of your own. “Block This Destination” in Connections works too.",
                        tint: .hectorNeutral,
                        compact: true
                    ) {
                        Button("Browse Lists") { state.blocklistTab = .lists }
                        Button("Add a Rule") { state.blocklistTab = .rules }
                    }
                }
            } else if shown.isEmpty {
                NoMatchCard(query: search.query)
            } else {
                let contacted = monitor.contactedCountries
                RowsCard(items: shown) { entry in
                    row(entry, contacted: contacted)
                }
            }
            Text("Hector shows traffic per app but blocks for every app. Blocking a destination for a single app, the way LuLu or Little Snitch do, needs a Network Extension signed with a paid Apple Developer account.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func matches(_ entry: BlockedEntry, _ search: BlocklistSearch) -> Bool {
        switch entry.content {
        case .list(let id): search.matches(id, HostsListCatalog.source(id)?.name)
        case .country(let code): search.matches(code, Countries.name(code))
        case .rule(let rule): search.matches(rule.target.description, rule.note)
        }
    }

    @ViewBuilder
    private func row(_ entry: BlockedEntry, contacted: [String: Int]) -> some View {
        switch entry.content {
        case .list(let id): ListRow(id: id)
        case .country(let code): countryRow(code, entry: entry, contacted: contacted[code] ?? 0)
        case .rule(let rule):
            RuleRow(rule: rule, isOn: entry.isInDraft, isPending: entry.isPending) { enabled in
                // A rule deleted from the draft comes back when it is switched on again.
                if enabled { blocking.restoreRule(rule) }
                blocking.setRule(rule.id, enabled: enabled)
            } accessory: {
                EmptyView()
            }
        }
    }

    private func countryRow(_ code: String, entry: BlockedEntry, contacted: Int) -> some View {
        BlockRow(
            id: entry.id, kind: "Country", title: Countries.name(code), figure: networks(code),
            toggleLabel: "Block all of \(Countries.name(code))", isOn: entry.isInDraft,
            set: { blocking.setCountry(code, blocked: $0) }
        ) {
            if entry.isPending { PendingPill(isOn: entry.isInDraft) }
        } details: {
            Text(contacted > 0 ? "\(contacted) destination\(contacted == 1 ? "" : "s") seen this session" : "Not contacted this session")
        } accessory: {
            EmptyView()
        }
    }

    /// The helper only reports the networks of all countries together: a figure for one country is
    /// known when it is the only one applied.
    private func networks(_ code: String) -> String? {
        guard blocking.applied.blockedCountries == [code], let count = blocking.helperStatus?.geoTableCount, count > 0 else { return nil }
        return "\(Display.count(count)) network\(count == 1 ? "" : "s")"
    }
}

extension ConnectionMonitor {
    /// Countries the apps talked to this session, with the number of destinations in each.
    var contactedCountries: [String: Int] {
        var counts: [String: Int] = [:]
        for app in apps.values {
            for destination in app.destinations.values {
                if let country = destination.country { counts[country, default: 0] += 1 }
            }
        }
        return counts
    }
}
