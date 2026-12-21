import HectorCore
import SwiftUI

/// The user's own rules, in two columns: what is always blocked, and what never is.
struct RulesTab: View {
    var body: some View {
        // One column when the window is narrow. The minimum keeps a third column from appearing
        // at the screen's maximum width.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 400), spacing: Spacing.xl, alignment: .top)],
                  alignment: .leading, spacing: Spacing.xl) {
            AlwaysBlockColumn()
            NeverBlockColumn()
        }
    }
}

// MARK: - Always block

private struct AlwaysBlockColumn: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state

    var body: some View {
        let search = BlocklistSearch(state.search)
        let rules = blocking.draft.rules.filter { search.matches($0.target.description, $0.note) }
        VStack(alignment: .leading, spacing: Spacing.md) {
            SectionHeader("Always block",
                          subtitle: "Domains go to /etc/hosts, addresses and ranges to pf (the macOS firewall). *.example.com only blocks example.com itself.")
            RuleInput()
            if blocking.draft.rules.isEmpty {
                Card {
                    Text("No rule yet. Add one above, or use “Block This Destination” in Connections.")
                        .foregroundStyle(.secondary)
                }
            } else if rules.isEmpty {
                NoMatchCard(query: search.query)
            } else {
                RowsCard(items: rules) { rule in
                    RuleRow(rule: rule, isOn: rule.isEnabled, isPending: blocking.isPending(rule)) { enabled in
                        blocking.setRule(rule.id, enabled: enabled)
                    } accessory: {
                        DeleteButton(help: "Delete this rule", label: "Delete rule \(rule.target)") { blocking.removeRule(rule.id) }
                    }
                }
            }
        }
    }
}

/// The new-rule field, its note and the Block button, with inline validation.
private struct RuleInput: View {
    @Environment(WindowState.self) private var state
    @Environment(BlockingController.self) private var blocking

    var body: some View {
        @Bindable var state = state
        let target = RuleTarget(state.newRule)
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                TextField("Domain, IP or range", text: $state.newRule)
                    .textFieldStyle(.roundedBorder)
                    .font(.dataMono)
                    .onSubmit(add)
                    .accessibilityLabel("New rule")
                TextField("Note (optional)", text: $state.newRuleNote)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                    .onSubmit(add)
                    .accessibilityLabel("Note for the new rule")
                Button("Block", action: add).disabled(target == nil)
            }
            if target == nil, !state.newRule.isEmpty {
                InputProblem("Not a valid domain, IP address or CIDR range.", kind: .danger)
            } else if let target, let entry = blocking.draft.allowlistEntry(overriding: target) {
                InputProblem("\(entry) is under “Never block”, which wins: this rule would have no effect until you remove it there.",
                             kind: .warning)
            }
        }
    }

    private func add() {
        if blocking.addRule(state.newRule, note: state.newRuleNote) {
            state.newRule = ""
            state.newRuleNote = ""
        }
    }
}

/// One personal rule, on this tab and in the table of what is in force.
struct RuleRow<Accessory: View>: View {
    @Environment(BlockingController.self) private var blocking
    let rule: Rule
    let isOn: Bool
    let isPending: Bool
    let set: (Bool) -> Void
    @ViewBuilder let accessory: Accessory

    var body: some View {
        BlockRow(
            id: "rule:\(rule.id)", kind: kind, title: rule.target.description, monospaced: true,
            toggleLabel: "Block \(rule.target)", isOn: isOn, set: set
        ) {
            if isPending { PendingPill(isOn: isOn) }
        } details: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(details).lineLimit(1).help(details)
                if isOn, let entry = blocking.overridingEntry(for: rule) {
                    StatusPill("Overridden by “Never block”", kind: .info, systemImage: "checkmark.circle", size: .small)
                        .help("“Never block” wins over your own rules. Remove \(entry) there to block it again.")
                }
            }
        } accessory: {
            accessory
        }
    }

    private var kind: String {
        switch rule.target {
        case .domain: "Domain"
        case .network(let cidr): cidr.isSingleAddress ? "IP" : "Range"
        }
    }

    /// "Ads seen in Safari · from Connections · Oct 4, 2026"
    private var details: String {
        let source = rule.source == .connections ? "from Connections" : "added by hand"
        return [rule.note, source, Display.day(rule.createdAt)].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Never block

/// The allowlist: names that are never blocked by name. It wins over the hosts lists and over the
/// user's own domain rules, and says so on every rule it cancels.
private struct NeverBlockColumn: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state

    var body: some View {
        let search = BlocklistSearch(state.search)
        let all = blocking.draft.allowedDomains.sorted()
        let entries = all.filter { search.matches($0) }.map(AllowedDomain.init)
        VStack(alignment: .leading, spacing: Spacing.md) {
            SectionHeader("Never block",
                          subtitle: "Wins over lists and your own domain rules. example.com also unblocks ads.example.com in lists. Addresses and countries still apply.")
            if blocking.isHelperReady && !blocking.helperSupportsAllowlist {
                Banner("The installed helper is too old for this",
                       message: "Until it is updated, Apply refuses a blocklist with names here.",
                       kind: .warning, systemImage: "arrow.triangle.2.circlepath")
            }
            input
            if all.isEmpty {
                Card {
                    Text("Nothing here yet. Add a name when a list breaks a site you need.")
                        .foregroundStyle(.secondary)
                }
            } else if entries.isEmpty {
                NoMatchCard(query: search.query)
            } else {
                RowsCard(items: entries) { AllowlistRow(domain: $0.id) }
            }
        }
    }

    private var input: some View {
        @Bindable var state = state
        let isValid = Blocklist.normalizedAllowedDomain(state.newAllowed) != nil
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                TextField("Domain", text: $state.newAllowed)
                    .textFieldStyle(.roundedBorder)
                    .font(.dataMono)
                    .onSubmit(add)
                    .accessibilityLabel("New name to never block")
                Button("Allow", action: add).disabled(!isValid)
            }
            if !isValid, !state.newAllowed.isEmpty { InputProblem("Not a valid domain.", kind: .danger) }
        }
    }

    private func add() {
        if blocking.allow(state.newAllowed) { state.newAllowed = "" }
    }
}

private struct AllowedDomain: Identifiable {
    let id: String
}

private struct AllowlistRow: View {
    @Environment(BlockingController.self) private var blocking
    let domain: String

    var body: some View {
        HStack(spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack(spacing: Spacing.sm) {
                    Text(domain).font(.dataMono).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    if blocking.isAllowPending(domain) { PendingPill(isOn: true) }
                }
                if let effect = effectText {
                    Text(effect).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Spacing.sm)
            DeleteButton(help: "Stop allowing this name", label: "Stop allowing \(domain)") { blocking.disallow(domain) }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .frame(minHeight: 48)
        .hoverHighlight("allow:\(domain)", cornerRadius: Radius.sm)
    }

    /// What the helper reported for this entry at the last apply.
    private var effectText: String? {
        guard let effect = blocking.allowlistEffect(domain) else { return nil }
        var parts: [String] = []
        if effect.listDomainsRemoved > 0 {
            let count = effect.listDomainsRemoved
            parts.append("unblocks \(Display.count(count)) list name\(count == 1 ? "" : "s")")
        }
        if !effect.overriddenRules.isEmpty {
            let count = effect.overriddenRules.count
            parts.append("overrides \(count) of your rule\(count == 1 ? "" : "s")")
        }
        return parts.isEmpty ? "nothing to unblock right now" : parts.joined(separator: " · ")
    }
}

// MARK: - Shared pieces

private struct DeleteButton: View {
    let help: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "trash") }
            .buttonStyle(.borderless)
            .help(help)
            .accessibilityLabel(label)
    }
}

/// Why the text in a field cannot be added, or what adding it would not do.
private struct InputProblem: View {
    let text: String
    let kind: StatusKind

    init(_ text: String, kind: StatusKind) {
        self.text = text
        self.kind = kind
    }

    var body: some View {
        Label(text, systemImage: kind == .danger ? "exclamationmark.circle" : "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(kind.color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
