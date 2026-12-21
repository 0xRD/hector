import AppKit
import Foundation
import HectorCore
import Observation
import Security

/// The user's blocklist (a draft saved on disk) and the helper that enforces it.
///
/// Edits only change the draft. "Apply" sends the draft to the helper, which recompiles and
/// enforces it; the helper's status then reports what is really applied.
@MainActor
@Observable
final class BlockingController {
    enum HelperState: Equatable {
        case checking
        case notInstalled
        case ready(HelperStatus)
        case unreachable(String)
    }

    private(set) var helper: HelperState = .checking
    private(set) var isWorking = false
    /// The installed helper's answer to `hello`, `nil` until it gave one.
    private(set) var helperInfo: HelperInfo?
    private(set) var lastError: String?

    var draft: Blocklist {
        didSet { saveDraft() }
    }

    private static var draftURL: URL {
        LegacyMigration.userDataDirectory.appending(path: "blocklist.json")
    }

    init() {
        #if DEBUG
        if DemoData.isEnabled {
            draft = DemoData.draftBlocklist
            helper = DebugSnapshot.helperState ?? .ready(DemoData.helperStatus)
            return
        }
        #endif
        draft = (try? Blocklist.load(from: Self.draftURL)) ?? Blocklist()
    }

    /// `HECTOR_DEMO=1` (debug builds): a sample blocklist, never saved; the helper is never contacted.
    private static var isDemo: Bool {
        #if DEBUG
        DemoData.isEnabled
        #else
        false
        #endif
    }

    // MARK: - State

    var helperStatus: HelperStatus? {
        if case .ready(let status) = helper { return status }
        return nil
    }

    var isHelperReady: Bool { helperStatus != nil }

    /// How the installed helper compares with the one inside this app, `nil` when they match.
    var helperMismatch: HelperMismatch? {
        guard let status = helperStatus else { return nil }
        return HelperMismatch.between(helperVersion: status.version, appVersion: HectorVersion.current,
                                      lacksFeatures: helperInfo?.isOutdated == true)
    }

    /// The helper should be updated from this app.
    var helperNeedsUpdate: Bool { helperMismatch?.needsHelperUpdate ?? false }

    /// Installed, but silent or too old: something to do in Settings → Helper.
    var helperNeedsAttention: Bool {
        if case .unreachable = helper { return true }
        return helperNeedsUpdate
    }

    /// What pf enforces right now.
    var applied: Blocklist { helperStatus?.blocklist ?? Blocklist() }

    /// What the draft is compared with. While the helper is silent, what it enforces is unknown,
    /// not empty: the draft then counts as unchanged, rather than as a list never applied.
    var comparedWith: Blocklist {
        switch helper {
        case .ready, .notInstalled: applied
        case .checking, .unreachable: draft
        }
    }

    /// What is enforced, in a few words: "2 lists · 3 rules", or `nil` when nothing is. Hosts lists
    /// count as much as rules: they are usually most of what is blocked.
    var enforcedSummary: String? {
        let applied = applied
        var parts: [String] = []
        let lists = applied.hostsLists.count
        if lists > 0 { parts.append("\(lists) list\(lists == 1 ? "" : "s")") }
        let rules = applied.rules.filter(\.isEnabled).count
        if rules > 0 { parts.append("\(rules) rule\(rules == 1 ? "" : "s")") }
        let countries = applied.blockedCountries.count
        if countries > 0 { parts.append("\(countries) countr\(countries == 1 ? "y" : "ies")") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Domains and networks blocked, for a second line: "113,627 domains".
    var enforcedVolume: String? {
        guard let status = helperStatus else { return nil }
        let domains = status.hostsDomainCount + (status.listDomainCount ?? 0)
        let networks = status.blockTableCount + status.geoTableCount
        var parts: [String] = []
        if domains > 0 { parts.append("\(Display.count(domains)) domain\(domains == 1 ? "" : "s")") }
        if networks > 0 { parts.append("\(Display.count(networks)) network\(networks == 1 ? "" : "s")") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What Apply would change, compared with what is applied.
    var changes: [BlocklistChange] { draft.changes(from: comparedWith) }

    var pendingChanges: Int { changes.count }

    /// What is blocked now or will be once the draft is applied.
    var blockedEntries: [BlockedEntry] { draft.blockedEntries(applied: comparedWith) }

    /// pf is on, Hector's rules are loaded, and there is something in them.
    var isEnforcing: Bool {
        guard let status = helperStatus else { return false }
        return status.pfEnabled && status.anchorLoaded && enforcedSummary != nil
    }

    func isPending(_ rule: Rule) -> Bool {
        comparedWith.rules.first { $0.id == rule.id }?.isEnabled != rule.isEnabled
    }

    // MARK: - Helper

    func refresh(statusTimeout: TimeInterval = 10) async {
        guard !Self.isDemo else { return }
        guard HelperClient.isInstalled else {
            helper = .notInstalled
            helperInfo = nil
            return
        }
        do {
            let response = try await Task.detached { try HelperClient.send(.status, timeout: statusTimeout) }.value
            handle(response)
            helperInfo = await Task.detached { try? HelperClient.info(timeout: 2) }.value
            // First run with the helper already set up elsewhere (CLI): start from what it enforces.
            if !FileManager.default.fileExists(atPath: Self.draftURL.path), let applied = helperStatus?.blocklist {
                draft = applied
            }
        } catch {
            helper = .unreachable(String(describing: error))
        }
    }

    func apply() async {
        let draft = draft
        await perform { .apply(draft, authorization: try HelperAuthorization.externalForm()) }
    }

    /// Back to what the helper enforces. Without its answer there is nothing to go back to, and
    /// the draft is the only copy of the user's blocklist.
    func discard() {
        guard isHelperReady else { return }
        draft = applied
    }

    /// Asks the helper to download the subscribed lists now. Needs the same approval as Apply.
    func refreshHostsLists() async {
        await perform { .refreshHostsLists(authorization: try HelperAuthorization.externalForm()) }
    }

    func flush() async {
        let sent = await perform { .flush(authorization: try HelperAuthorization.externalForm()) }
        // Not after a cancelled password dialog: nothing was removed then.
        if sent, lastError == nil { draft = Blocklist() }
    }

    /// Builds the request off the main thread (getting the authorization may show the system
    /// password dialog), then sends it.
    /// `false` when nothing was sent or the helper could not be reached.
    @discardableResult
    private func perform(_ makeRequest: @escaping @Sendable () throws -> HelperRequest) async -> Bool {
        guard !Self.isDemo else { return false }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            let response = try await Task.detached { try HelperClient.sendChecked(makeRequest()) }.value
            handle(response)
            return true
        } catch let error as HelperAuthorization.AuthorizationError where error.status == errAuthorizationCanceled {
            return false
        } catch {
            lastError = String(describing: error)
            return false
        }
    }

    private func handle(_ response: HelperResponse) {
        switch response {
        case .status(let status): helper = .ready(status)
        case .failure(let message): lastError = message
        case .snapshot, .processes, .toolOutput, .hello, .rootPersistence: break
        }
    }

    // MARK: - Install

    /// Runs `hectord install` as root. macOS shows its own administrator password prompt.
    func installHelper() async {
        guard let binary = Self.bundledHelper else {
            lastError = "hectord was not found next to the app."
            return
        }
        guard !Self.isDemo, !isWorking else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        let updating = HelperClient.isInstalled
        switch await AdministratorScript.run("\(AdministratorScript.shellQuoted(binary.path)) install",
                                             prompt: updating ? "Hector wants to update its helper." : "Hector wants to install its helper.") {
        case .cancelled:
            // Nothing changed: no wait, and what was installed is still what answers.
            return
        case .failure(let message):
            await refresh()
            lastError = message
            return
        case .success:
            break
        }
        // launchd starts the new helper a moment after the installer returns, and the old one's
        // socket file may still be there meanwhile: wait until a helper of this version answers.
        var answered = false
        var attempts = 0
        while !answered, attempts < 60 {
            attempts += 1
            let info = await Task.detached { try? HelperClient.info(timeout: 1) }.value
            if let info, info.version == HectorVersion.current, !info.isOutdated {
                answered = true
            } else {
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        // The new helper restores the blocklist before it answers `status`: with large lists or
        // countries that takes a while, so this first status waits longer than the usual one.
        await refresh(statusTimeout: 60)
        if !answered, lastError == nil {
            lastError = "The helper was installed but has not answered yet. See \(HelperPaths.logFile), then press Retry."
        }
    }

    func uninstallHelper() async {
        guard !Self.isDemo, !isWorking else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        let result = await AdministratorScript.run(
            "\(AdministratorScript.shellQuoted(HelperPaths.installedBinary)) uninstall",
            prompt: "Hector wants to remove its helper and every rule it enforces.")
        await refresh()
        if case .failure(let message) = result { lastError = message }
    }

    /// `Hector.app/Contents/Helpers/hectord`, or next to the executable when run with `swift run`.
    static var bundledHelper: URL? {
        let candidates = [
            Bundle.main.bundleURL.appending(path: "Contents/Helpers/hectord"),
            Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "hectord"),
        ].compactMap { $0 }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    // MARK: - Editing the draft

    func isCountryBlocked(_ code: String) -> Bool {
        draft.blockedCountries.contains(code)
    }

    func setCountry(_ code: String, blocked: Bool) {
        draft.setCountry(code, blocked: blocked)
    }

    // MARK: Hosts lists

    func isListEnabled(_ id: String) -> Bool {
        draft.hostsLists.contains(id)
    }

    func setList(_ id: String, enabled: Bool) {
        draft.setHostsList(id, enabled: enabled)
    }

    /// What the helper reports about a list, `nil` before its first download.
    func listState(_ id: String) -> HostsListState? {
        helperStatus?.hostsLists?.first { $0.id == id }
    }

    /// `false` when the installed helper predates hosts lists and would ignore them.
    var helperSupportsLists: Bool {
        helperStatus?.hostsLists != nil
    }

    // MARK: - Allowlist

    /// Adds an allowlist entry; `false` when the text is not a host name.
    @discardableResult
    func allow(_ text: String) -> Bool {
        draft.setAllowed(text.trimmingCharacters(in: .whitespaces), allowed: true)
    }

    func disallow(_ domain: String) {
        draft.setAllowed(domain, allowed: false)
    }

    /// Whether an entry is in the draft but not applied yet, or the other way round.
    func isAllowPending(_ domain: String) -> Bool {
        draft.allowedDomains.contains(domain) != comparedWith.allowedDomains.contains(domain)
    }

    /// What the helper reports this entry overrode, once applied; `nil` before or with an older helper.
    func allowlistEffect(_ domain: String) -> AllowlistEffect? {
        helperStatus?.allowlistEffects?.first { $0.domain == domain }
    }

    /// The allowlist entry that cancels this rule (the allowlist wins), or `nil`.
    func overridingEntry(for rule: Rule) -> String? {
        draft.allowlistEntry(overriding: rule.target)
    }

    /// `false` when the installed helper predates the allowlist and would refuse it.
    var helperSupportsAllowlist: Bool {
        helperStatus?.allowlistEffects != nil
    }

    /// The draft's rule that blocks exactly `address`, when it is switched on. A rule switched off
    /// in Blocklists blocks nothing, so the address reads as not blocked.
    func addressRule(_ address: IPAddress) -> Rule? {
        draft.addressRule(for: address).flatMap { $0.isEnabled ? $0 : nil }
    }

    /// Removes the address's rule when it is on; switches it back on when it is off (keeping its
    /// note); adds one otherwise.
    func toggleAddress(_ address: IPAddress, note: String) {
        if let rule = draft.addressRule(for: address) {
            if rule.isEnabled {
                draft.rules.removeAll { $0.id == rule.id }
            } else {
                setRule(rule.id, enabled: true)
            }
        } else {
            draft.rules.append(Rule(target: .network(CIDR(address)), note: note, source: .connections))
        }
    }

    /// Adds a rule typed by the user; returns `false` when the text is neither a domain nor a network.
    @discardableResult
    func addRule(_ text: String, note: String) -> Bool {
        guard let target = RuleTarget(text) else { return false }
        let trimmedNote = note.trimmingCharacters(in: .whitespaces)
        draft.rules.insert(Rule(target: target, note: trimmedNote.isEmpty ? nil : trimmedNote), at: 0)
        return true
    }

    func setRule(_ id: Rule.ID, enabled: Bool) {
        guard let index = draft.rules.firstIndex(where: { $0.id == id }) else { return }
        draft.rules[index].isEnabled = enabled
    }

    /// Puts back a rule deleted from the draft but still in force.
    func restoreRule(_ rule: Rule) {
        guard !draft.rules.contains(where: { $0.id == rule.id }) else { return }
        draft.rules.append(rule)
    }

    func removeRule(_ id: Rule.ID) {
        draft.rules.removeAll { $0.id == id }
    }

    private func saveDraft() {
        guard !Self.isDemo else { return }
        try? FileManager.default.createDirectory(at: Self.draftURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? draft.save(to: Self.draftURL)
    }
}
