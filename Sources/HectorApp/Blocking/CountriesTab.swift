import HectorCore
import SwiftUI

/// One switch per country: the usual suspects, those contacted this session, then all the others.
struct CountriesTab: View {
    @Environment(ConnectionMonitor.self) private var monitor
    @Environment(WindowState.self) private var state

    private static let commonlyBlocked = ["CN", "RU", "IR", "KP", "BY"]
    private static let allCountries = WorldData.countryCodes.sorted { Countries.name($0) < Countries.name($1) }

    var body: some View {
        @Bindable var state = state
        let contacted = monitor.contactedCountries
        let search = BlocklistSearch(state.search)
        let match: (String) -> Bool = { search.matches($0, Countries.name($0)) }
        let common = Self.commonlyBlocked.filter(match)
        let seen = contacted.keys.filter { !Self.commonlyBlocked.contains($0) && match($0) }
            .sorted { Countries.name($0) < Countries.name($1) }
        let others = Self.allCountries.filter { !Self.commonlyBlocked.contains($0) && contacted[$0] == nil && match($0) }

        VStack(alignment: .leading, spacing: Spacing.lg) {
            Text("Blocks every IP range of a country (DB-IP Lite, IPv4 and IPv6). All off by default.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            group("Commonly blocked", common, contacted: contacted)
            group("Contacted this session", seen, contacted: contacted)
            if search.isEmpty {
                DisclosureGroup("All other countries (\(others.count))", isExpanded: $state.showAllCountries) {
                    card(others, contacted: contacted).padding(.top, Spacing.sm)
                }
            } else {
                group("Other countries", others, contacted: contacted)
                if common.isEmpty && seen.isEmpty && others.isEmpty { NoMatchCard(query: search.query) }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ codes: [String], contacted: [String: Int]) -> some View {
        if !codes.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                SectionHeader(title)
                card(codes, contacted: contacted)
            }
        }
    }

    private func card(_ codes: [String], contacted: [String: Int]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Spacing.lg)], spacing: 0) {
            ForEach(codes, id: \.self) { code in
                CountryRow(code: code, contactedCount: contacted[code] ?? 0)
            }
        }
        .padding(Spacing.xs)
        .cardSurface()
    }
}

private struct CountryRow: View {
    @Environment(BlockingController.self) private var blocking
    let code: String
    let contactedCount: Int

    var body: some View {
        let name = Countries.name(code)
        let blocked = blocking.isCountryBlocked(code)
        HStack(spacing: Spacing.sm + 2) {
            CountryBadge(code: code, showName: false)
            Text(name).fontWeight(.medium).lineLimit(1)
            if blocked != blocking.comparedWith.blockedCountries.contains(code) { PendingPill(isOn: blocked) }
            Spacer(minLength: Spacing.xs)
            if contactedCount > 0 {
                Text("\(contactedCount) seen")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("\(contactedCount) destination\(contactedCount == 1 ? "" : "s") contacted this session")
            }
            BlockSwitch(label: "Block all of \(name)", isOn: blocked) { blocking.setCountry(code, blocked: $0) }
        }
        .padding(.horizontal, Spacing.md)
        .frame(minHeight: 44)
        .hoverHighlight("country:\(code)", cornerRadius: Radius.sm)
    }
}
