import Foundation
import HectorCore
import CoreGraphics
import Observation

/// What the user picked or points at in the main window.
///
/// Kept in an observable object owned by the app rather than in `@State`: in the macOS 27 SDK
/// `@State` is a macro whose plugin ships only with Xcode, and Hector must build with the
/// Command Line Tools alone.
@MainActor
@Observable
final class WindowState {
    var sidebarSelection: SidebarItem? = .allApps
    /// Sidebar sections the user folded, by title.
    var collapsedSidebarSections: Set<String> = []
    /// The app the Connections screen is narrowed to; `nil` shows every app.
    var appFilter: AppGroup.ID?
    var selectedDestination: DestinationRef?
    /// Destination under the pointer, on the map or in the list.
    var hovered: DestinationRef?
    var filter: DestinationFilter = .all
    /// The country the Connections screen is narrowed to (ISO code); `nil` shows every country.
    var countryFilter: String?
    /// Country whose bubble or line is under the pointer, on the world view of the map.
    var hoveredCountry: String?
    var mapViewport = MapViewport.world
    /// The viewport when the current pinch or drag began.
    var mapGestureStart: MapViewport?
    var search = ""
    /// Details panels, one per screen: a screen's panel opens when something is picked there,
    /// and switching screens cannot close another screen's panel (an inspector that goes away
    /// writes `false` to its binding).
    var showInspector = false
    /// The destination whose panel the user closed: it stays closed for that one, even when
    /// the live list writes the same selection again, and opens again for another pick.
    var inspectorClosedFor: DestinationRef?
    var showPersistenceDetails = false
    var showProcessDetails = false
    var showTapDetails = false
    // Blocklists screen
    var blocklistTab = BlocklistTab.active
    var showAllCountries = false
    var newRule = ""
    var newRuleNote = ""
    /// The allowlist entry being typed in Blocklists.
    var newAllowed = ""
    var showUninstall = false
    var uninstallPhase = UninstallPhase.confirm
    // Security screens
    var selectedPersistenceItem: PersistenceItem.ID?
    /// Only the items with a warning, those the headline counts.
    var persistenceToReviewOnly = false
    var selectedProcess: RunningProcess.ID?
    var processesFlaggedOnly = false
    /// Only processes other machines can connect to.
    var processesListeningOnly = false
    var processesAsTree = true
    /// Apple's own processes are most of the list and rarely the question.
    var processesShowApple = false
    /// Set by clicking a column header; empty keeps the tree (or the flat list by name). Any
    /// sort shows a flat list: a tree has no single order.
    var processesSortOrder: [KeyPathComparator<ProcessRow>] = []
    /// A switched-off tap receives nothing; apps such as DockDoor leave dozens of them.
    var tapsShowSwitchedOff = false
    // Settings
    var settingsTab = SettingsTab.general
    var apiKeyDraft = ""

    /// Shows a section of the Settings screen, or the last one seen. The window must be open.
    func openSettings(_ tab: SettingsTab? = nil) {
        if let tab { settingsTab = tab }
        sidebarSelection = .settings
    }

    /// Records that the pointer entered or left a row of the destination list.
    ///
    /// The change is applied on the next turn of the main actor, not inside the callback: a
    /// `List` row's hover handler can run while AppKit's NSTableView is still adding or laying out
    /// its rows (the pointer is already over the window at launch, and rows arrive every second).
    /// Writing `hovered` there invalidates the window, and SwiftUI then updates both tables from
    /// inside their own delegate call, which AppKit reports as "reentrant operation in its
    /// NSTableView delegate". Redundant writes are skipped too: with the Swift 6.1 toolchain, an
    /// `@Observable` property can notify its observers even when the value does not change.
    func hoverListRow(_ ref: DestinationRef, inside: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if inside {
                if self.hovered != ref { self.hovered = ref }
            } else if self.hovered == ref {
                self.hovered = nil
            }
        }
    }
}

enum UninstallPhase: Equatable {
    case confirm
    case working
    case failed(String)
}
