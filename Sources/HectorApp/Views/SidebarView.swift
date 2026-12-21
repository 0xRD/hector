import SwiftUI

/// The sidebar is navigation only: one entry per screen, short and static. Filtering by app
/// happens on the Connections screen.
enum SidebarItem: Hashable {
    /// Netbite's map and list of connections, for every app or the one in `WindowState.appFilter`.
    case allApps
    case blocklists
    case persistence
    case processes
    case checkup
    case keyboardTaps
    case captureDevices
    /// Last in the list, apart from the screens that watch something.
    case settings
}

struct SidebarView: View {
    @Environment(ConnectionMonitor.self) private var monitor
    @Environment(BlockingController.self) private var blocking
    @Environment(SecurityController.self) private var security
    @Environment(CheckupController.self) private var checkup
    @Environment(PrivacyController.self) private var privacy
    @Environment(WindowState.self) private var state
    @Binding var selection: SidebarItem?

    var body: some View {
        VStack(spacing: 0) {
            list
            ProtectionStatusFooter(selection: $selection)
        }
    }

    private var list: some View {
        List(selection: $selection) {
            Section(isExpanded: expanded("Netbite")) {
                SidebarLabel("Connections", figure: "\(monitor.liveConnectionCount)", summary: connectionsSummary,
                             systemImage: "globe", tint: .hectorOK)
                    .tag(SidebarItem.allApps)
                SidebarLabel("Blocklists", summary: blocklistSummary, systemImage: "nosign", tint: .hectorDanger) {
                    if blocking.pendingChanges > 0 {
                        StatusPill("\(blocking.pendingChanges) pending", kind: .warning, systemImage: "clock", size: .small)
                    }
                }
                .tag(SidebarItem.blocklists)
            } header: {
                SidebarSectionHeader("Netbite", isExpanded: expanded("Netbite"))
            }
            Section(isExpanded: expanded("Security")) {
                let persistence = security.persistenceToReview
                SidebarLabel("Persistence", figure: persistence > 0 ? nil : security.persistence.map { "\($0.items.count)" },
                             summary: persistenceSummary, systemImage: "arrow.triangle.2.circlepath") {
                    if persistence > 0 { StatusPill("\(persistence)", kind: .warning, size: .small) }
                }
                .tag(SidebarItem.persistence)
                let flagged = security.flaggedProcessCount
                SidebarLabel("Processes", figure: flagged > 0 ? nil : security.processes.map { "\($0.processes.count)" },
                             summary: processesSummary, systemImage: "cpu") {
                    if flagged > 0 { StatusPill("\(flagged)", kind: .danger, systemImage: "exclamationmark.triangle.fill", size: .small) }
                }
                .tag(SidebarItem.processes)
                let settings = checkup.toReviewCount
                SidebarLabel("Checkup", figure: settings > 0 ? nil : checkup.report.map { "\($0.passedCount)" },
                             summary: checkupSummary, systemImage: "checklist") {
                    if settings > 0 { StatusPill("\(settings)", kind: .warning, size: .small) }
                }
                .tag(SidebarItem.checkup)
            } header: {
                SidebarSectionHeader("Security", isExpanded: expanded("Security"))
            }
            Section(isExpanded: expanded("Privacy")) {
                PrivacySidebarRows(privacy: privacy)
            } header: {
                SidebarSectionHeader("Privacy", isExpanded: expanded("Privacy"))
            }
            Section {
                SidebarLabel("Settings", summary: settingsSummary, systemImage: "gearshape", tint: .hectorNeutral) {
                    if blocking.helperNeedsAttention {
                        StatusPill("Helper", kind: .warning, size: .small)
                    }
                }
                .tag(SidebarItem.settings)
            }
        }
        .listStyle(.sidebar)
    }

    /// Whether a section shows its rows; the sidebar's own chevron and the header both write it.
    private func expanded(_ section: String) -> Binding<Bool> {
        Binding(
            get: { !state.collapsedSidebarSections.contains(section) },
            set: { expanded in
                if expanded {
                    state.collapsedSidebarSections.remove(section)
                } else {
                    state.collapsedSidebarSections.insert(section)
                }
            }
        )
    }

    private var connectionsSummary: String {
        "\(monitor.apps.count) apps · \(monitor.liveConnectionCount) live"
    }

    private var persistenceSummary: String {
        guard let report = security.persistence else { return security.isScanningPersistence ? "Scanning…" : "Launch items, extensions…" }
        let noted = security.persistenceToReview
        return "\(report.items.count) items" + (noted > 0 ? " · \(noted) to review" : "")
    }

    private var processesSummary: String {
        guard let snapshot = security.processes else { return "Tree, signatures, flags" }
        let flagged = security.flaggedProcessCount
        return "\(snapshot.processes.count) running" + (flagged > 0 ? " · \(flagged) flagged" : "")
    }

    private var checkupSummary: String {
        guard let report = checkup.report else { return checkup.isRunning ? "Checking…" : "SIP, FileVault, firewall…" }
        let toReview = checkup.toReviewCount
        return "\(report.passedCount) of \(report.results.count) pass" + (toReview > 0 ? " · \(toReview) to review" : "")
    }

    private var settingsSummary: String {
        blocking.helperNeedsAttention ? "The helper needs a look" : "General, helper, notifications, API keys"
    }

    private var blocklistSummary: String {
        guard blocking.isHelperReady else { return "Helper not installed" }
        return blocking.enforcedSummary ?? "Nothing blocked"
    }
}

/// A sidebar section title that folds or unfolds the section wherever it is clicked, not only on
/// the chevron AppKit shows at the end of the line.
private struct SidebarSectionHeader: View {
    let title: String
    let isExpanded: Binding<Bool>

    init(_ title: String, isExpanded: Binding<Bool>) {
        self.title = title
        self.isExpanded = isExpanded
    }

    var body: some View {
        Text(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(Motion.standard) { isExpanded.wrappedValue.toggle() }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(isExpanded.wrappedValue ? "Hides this section" : "Shows this section")
    }
}
