import HectorCore
import SwiftUI

/// One line of a Blocklists table: kind, name with its details, a figure, a switch.
struct BlockRow<Badges: View, Details: View, Accessory: View>: View {
    let id: String
    let kind: String
    let title: String
    var monospaced = false
    var figure: String?
    /// Spoken name of the switch.
    let toggleLabel: String
    let isOn: Bool
    let set: (Bool) -> Void
    @ViewBuilder let badges: Badges
    @ViewBuilder let details: Details
    /// After the switch: a delete button.
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: Spacing.md) {
            Text(kind)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack(spacing: Spacing.sm) {
                    Text(title)
                        .font(monospaced ? Font.dataMono : Font.body.weight(.medium))
                        .foregroundStyle(isOn ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    badges
                }
                details
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Spacing.sm)
            if let figure {
                Text(figure)
                    .font(.dataMonoCaption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            BlockSwitch(label: toggleLabel, isOn: isOn, set: set)
            accessory
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .frame(minHeight: 48)
        .hoverHighlight(id, cornerRadius: Radius.sm)
    }
}

/// The clay switch that blocks something.
struct BlockSwitch: View {
    let label: String
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        Toggle(label, isOn: Binding(get: { isOn }, set: { set($0) }))
            .toggleStyle(.switch)
            .tint(.hectorDangerTint)
            .labelsHidden()
    }
}

/// "Not applied" or "Will be removed", while the draft and the helper disagree.
struct PendingPill: View {
    let isOn: Bool

    var body: some View {
        StatusPill(isOn ? "Not applied" : "Will be removed", kind: .warning, systemImage: "clock", size: .small)
    }
}

/// Rows in one card, separated by hairlines.
struct RowsCard<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id {
                    Divider().padding(.horizontal, Spacing.md)
                }
            }
        }
        .padding(Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// The text of the toolbar's search field, matched against any of the names of a row.
struct BlocklistSearch {
    let query: String

    init(_ text: String) {
        query = text.trimmingCharacters(in: .whitespaces)
    }

    var isEmpty: Bool { query.isEmpty }

    func matches(_ fields: String?...) -> Bool {
        isEmpty || fields.contains { $0?.localizedCaseInsensitiveContains(query) == true }
    }
}

/// Shown when the search leaves nothing on a tab.
struct NoMatchCard: View {
    let query: String

    var body: some View {
        Card {
            EmptyStateView("Nothing matches “\(query)”", systemImage: "magnifyingglass",
                           message: "The search only looks in this tab.", tint: .hectorNeutral, compact: true)
        }
    }
}
