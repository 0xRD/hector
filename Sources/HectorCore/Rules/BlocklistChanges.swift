import Foundation

/// One difference between the blocklist in force and the draft being edited.
public enum BlocklistChange: Hashable, Sendable {
    public enum Subject: Hashable, Sendable {
        case rule(RuleTarget)
        /// A hosts list, by identifier.
        case list(String)
        /// ISO 3166-1 alpha-2 code.
        case country(String)
    }

    case block(Subject)
    case unblock(Subject)
    /// A rule that blocks nothing (switched off) was added or deleted.
    case editSwitchedOffRule(RuleTarget)
    case allow(String)
    case disallow(String)
}

/// Something the blocklist in force or the draft blocks.
public struct BlockedEntry: Identifiable, Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        /// A hosts list, by identifier.
        case list(String)
        /// ISO 3166-1 alpha-2 code.
        case country(String)
        case rule(Rule)
    }

    public let content: Content
    /// Enforced by the helper right now.
    public let isApplied: Bool
    /// Still blocked once the draft is applied.
    public let isInDraft: Bool

    public var isPending: Bool { isApplied != isInDraft }

    public var id: String {
        switch content {
        case .list(let id): "list:\(id)"
        case .country(let code): "country:\(code)"
        case .rule(let rule): "rule:\(rule.id)"
        }
    }
}

extension Blocklist {
    /// What applying this blocklist changes in `applied`: rules in the order of the draft then
    /// deleted ones, hosts lists, countries, allowlist entries.
    public func changes(from applied: Blocklist) -> [BlocklistChange] {
        let before = Dictionary(applied.rules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(rules.map(\.id))
        var changes: [BlocklistChange] = []
        for rule in rules where before[rule.id]?.isEnabled != rule.isEnabled {
            if rule.isEnabled {
                changes.append(.block(.rule(rule.target)))
            } else {
                changes.append(before[rule.id] == nil ? .editSwitchedOffRule(rule.target) : .unblock(.rule(rule.target)))
            }
        }
        for rule in applied.rules where !kept.contains(rule.id) {
            changes.append(rule.isEnabled ? .unblock(.rule(rule.target)) : .editSwitchedOffRule(rule.target))
        }
        for id in applied.hostsLists.symmetricDifference(hostsLists).sorted() {
            changes.append(hostsLists.contains(id) ? .block(.list(id)) : .unblock(.list(id)))
        }
        for code in applied.blockedCountries.symmetricDifference(blockedCountries).sorted() {
            changes.append(blockedCountries.contains(code) ? .block(.country(code)) : .unblock(.country(code)))
        }
        for domain in applied.allowedDomains.symmetricDifference(allowedDomains).sorted() {
            changes.append(allowedDomains.contains(domain) ? .allow(domain) : .disallow(domain))
        }
        return changes
    }

    /// Everything blocked by `applied`, by this draft, or by both: hosts lists in catalog order,
    /// countries by code, then rules (the draft's order, then those it deleted). Rules switched
    /// off on both sides block nothing and are left out.
    public func blockedEntries(applied: Blocklist) -> [BlockedEntry] {
        let catalog = HostsListCatalog.all.map(\.id)
        let subscribed = hostsLists.union(applied.hostsLists)
        // A list this version does not know (a blocklist saved by a newer one) goes last.
        let lists = catalog.filter(subscribed.contains) + subscribed.subtracting(catalog).sorted()
        let countries = blockedCountries.union(applied.blockedCountries).sorted()
        let enforced = Set(applied.rules.filter(\.isEnabled).map(\.id))
        let kept = Set(rules.map(\.id))

        var entries = lists.map {
            BlockedEntry(content: .list($0), isApplied: applied.hostsLists.contains($0), isInDraft: hostsLists.contains($0))
        }
        entries += countries.map {
            BlockedEntry(content: .country($0), isApplied: applied.blockedCountries.contains($0),
                         isInDraft: blockedCountries.contains($0))
        }
        entries += rules.filter { $0.isEnabled || enforced.contains($0.id) }.map {
            BlockedEntry(content: .rule($0), isApplied: enforced.contains($0.id), isInDraft: $0.isEnabled)
        }
        entries += applied.rules.filter { $0.isEnabled && !kept.contains($0.id) }.map {
            BlockedEntry(content: .rule($0), isApplied: true, isInDraft: false)
        }
        return entries
    }
}
