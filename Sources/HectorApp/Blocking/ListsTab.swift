import HectorCore
import SwiftUI

/// The built-in hosts lists catalog, one switch per list, with what the helper holds. Switching a
/// list is a pending change, like a country.
struct ListsTab: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state

    var body: some View {
        let search = BlocklistSearch(state.search)
        let sources = HostsListCatalog.all.filter { search.matches($0.name, $0.summary) }
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Community lists of ads, trackers and malware domains, added to /etc/hosts. The helper downloads them and checks for updates every week.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if blocking.isHelperReady && !blocking.helperSupportsLists {
                Banner("The installed helper is too old for lists", message: "It would ignore them until it is updated.",
                       kind: .warning, systemImage: "arrow.triangle.2.circlepath")
            }
            if sources.isEmpty {
                NoMatchCard(query: search.query)
            } else {
                RowsCard(items: sources) { ListRow(id: $0.id, showsAbout: true) }
            }
        }
    }
}

/// One hosts list, on this tab and on Active.
struct ListRow: View {
    @Environment(BlockingController.self) private var blocking
    let id: String
    /// Adds what the list is, its license and a link to its page.
    var showsAbout = false

    var body: some View {
        let source = HostsListCatalog.source(id)
        let name = source?.name ?? id
        let enabled = blocking.isListEnabled(id)
        let applied = blocking.comparedWith.hostsLists.contains(id)
        let state = blocking.listState(id)
        BlockRow(
            id: "list:\(id)", kind: "List", title: name, figure: Self.figure(state),
            toggleLabel: "Subscribe to \(name)", isOn: enabled,
            set: { blocking.setList(id, enabled: $0) }
        ) {
            if enabled != applied {
                PendingPill(isOn: enabled)
            } else if applied, blocking.isHelperReady, state?.updatedAt == nil {
                StatusPill("Not downloaded", kind: state?.lastError == nil ? .neutral : .danger, size: .small)
            }
        } details: {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                if showsAbout, let source {
                    Text(source.summary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Spacing.xs) {
                    Text(blocking.isHelperReady || state != nil || !applied ? Self.detail(state) : "Unknown until the helper answers")
                    if showsAbout, let source {
                        Text("·")
                        Link("\(source.license), about this list", destination: source.homepage)
                    }
                }
                if let error = state?.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.hectorWarning)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        } accessory: {
            EmptyView()
        }
    }

    private static func figure(_ state: HostsListState?) -> String? {
        guard let state, state.updatedAt != nil else { return nil }
        return "\(Display.count(state.domainCount)) domains"
    }

    /// "Updated 3 days ago", or why there is no copy yet.
    private static func detail(_ state: HostsListState?) -> String {
        guard let state, let updated = state.updatedAt else { return "Downloaded by the helper when you apply" }
        var text = "Updated \(Display.relative(updated))"
        if state.invalidLines > 0 {
            text += " · \(Display.count(state.invalidLines)) invalid line\(state.invalidLines == 1 ? "" : "s") ignored"
        }
        return text
    }
}

extension BlockingController {
    /// There are subscribed lists, and a helper that can download them again.
    var canRefreshLists: Bool {
        isHelperReady && helperSupportsLists && !applied.hostsLists.isEmpty
    }
}
