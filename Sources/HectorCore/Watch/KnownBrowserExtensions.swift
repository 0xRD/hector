import Foundation

extension KnownSet {
    static let extensionGroup = PersistenceItem.Category.browserExtension.rawValue

    static func extensionGroup(of browser: String) -> String { "\(extensionGroup):\(browser)" }

    /// Records the browser extensions of a scan as seen and returns the ids never seen before.
    ///
    /// Each browser is a group of its own, because macOS can keep one browser's folder closed and
    /// open another's. A browser that could not be read is left as it was: what was known in it
    /// stays known, and allowing its folder later announces only what appeared since the last
    /// time it was read, or nothing if it never was.
    /// - Parameter items: the extensions of `report` to consider.
    public mutating func admitBrowserExtensions(_ items: [PersistenceItem], report: PersistenceReport) -> [String] {
        let closed = Set(report.refusedFolders.map(\.owner))
        let failed = Set(report.sources.filter { !$0.notes.isEmpty }.map(\.name))
        // Up to 0.6.1 all browsers shared one group, or one group per set of closed browsers.
        let shared = groups.filter { $0 == Self.extensionGroup || $0.hasPrefix("\(Self.extensionGroup)-without:") }
        let sharedKeys = shared.reduce(into: Set<String>()) { $0.formUnion(keys[$1] ?? []) }

        var fresh: [String] = []
        for browser in PersistenceScanner.browserNames {
            let ids = items.filter { $0.details["browser"] == browser }.map(\.id)
            if ids.isEmpty && (closed.contains(browser) || failed.contains(browser)) { continue }
            let group = Self.extensionGroup(of: browser)
            // Hector has read this browser before if it knows one of its extensions.
            if !groups.contains(group), ids.contains(where: sharedKeys.contains) {
                _ = admit(sharedKeys.sorted(), group: group)
            }
            fresh += admit(ids, group: group)
        }
        // The old groups are needed until every browser has been read once.
        if PersistenceScanner.browserNames.allSatisfy({ groups.contains(Self.extensionGroup(of: $0)) }) {
            shared.forEach { reset(group: $0) }
        }
        return fresh
    }
}
