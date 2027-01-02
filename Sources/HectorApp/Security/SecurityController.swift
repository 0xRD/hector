import AppKit
import Foundation
import HectorCore
import Observation

/// The persistence scan, the process list, and what is known about the code behind them: code
/// signatures (computed locally) and VirusTotal results (looked up only when the user asks).
@MainActor
@Observable
final class SecurityController {
    enum SignatureState: Equatable, Sendable {
        case analyzing
        case analyzed(CodeSignatureInfo)
        case failed(String)
    }

    enum VirusTotalState: Equatable, Sendable {
        /// Hashing the file, or waiting for a free slot (4 lookups per minute), or on the network.
        case checking
        case done(VirusTotalLookup)
        case failed(String)
    }

    // MARK: Persistence

    private(set) var persistence: PersistenceReport?
    private(set) var isScanningPersistence = false
    /// Why login items are missing, when the helper could not list them.
    private(set) var persistenceHelperIssue: String?
    /// The last scan had the helper's report of root-only locations.
    private(set) var persistenceThroughHelper = false
    /// The helper's report lists root's cron jobs, login hooks and keys without their text.
    private(set) var rootDetailsHidden = false
    /// Items that appeared since an earlier scan (this launch or a previous one), until the user
    /// marks them as seen.
    private(set) var newPersistenceItems: Set<PersistenceItem.ID> = []
    /// Known items that now run something else, with what changed, until marked as seen.
    private(set) var changedPersistenceItems: [PersistenceItem.ID: [String]] = [:]
    /// Folders the user chose in the panel and that macOS kept closed all the same.
    private(set) var stillClosedFolders: Set<RefusedFolder> = []
    /// Called with the items that just appeared, after their signatures were read.
    @ObservationIgnored var onNewPersistenceItems: (([PersistenceItem]) -> Void)?
    /// Called with the known items that just started running something else, and what changed.
    @ObservationIgnored var onChangedPersistenceItems: (([(item: PersistenceItem, changes: [String])]) -> Void)?
    @ObservationIgnored private lazy var knownPrograms = KnownPrograms.load()
    @ObservationIgnored private let knownPersistenceFile = KnownSetFile(named: "known-persistence")
    @ObservationIgnored private lazy var knownPersistence = knownPersistenceFile.load()
    var includeAppleItems = false

    // MARK: Processes

    private(set) var processes: ProcessSnapshot?
    private(set) var processFlags: [Int32: Set<ProcessFlag>] = [:]
    private(set) var processesThroughHelper = false
    private(set) var isLoadingProcesses = false

    // MARK: Code

    /// Keyed by the path that was analyzed: an executable or a bundle.
    private(set) var signatures: [String: SignatureState] = [:]
    /// The file as it was when its signature was read: a replaced program is analyzed again.
    @ObservationIgnored private var stamps: [String: FileStamp] = [:]
    /// Keyed by the same path as `signatures`.
    private(set) var virusTotal: [String: VirusTotalState] = [:]
    /// Read lazily from views, so not observed: filling it must not trigger a view update.
    @ObservationIgnored private var quarantine: [String: QuarantineInfo?] = [:]
    @ObservationIgnored private var virusTotalTask: Task<Void, Never>?
    private(set) var isCheckingAll = false
    /// The free tier's quota is used up (refused locally or by VirusTotal): "Check all" stops.
    private(set) var quotaExhausted = false
    /// Look up every non-Apple item of Persistence and Processes after each scan, without a
    /// click. Off by default: it spends the user's free quota (4 per minute, 500 per day; results
    /// are cached for 7 days, so after the first day only new code is looked up).
    var looksUpAutomatically: Bool = UserDefaults.standard.bool(forKey: "virusTotalAutomatic") {
        didSet { UserDefaults.standard.set(looksUpAutomatically, forKey: "virusTotalAutomatic") }
    }

    // MARK: API key

    private(set) var hasAPIKey = false
    private(set) var keyMessage: String?
    private let keyStore = APIKeyStore()
    /// Read from the Keychain at the first lookup, then kept for the session: each read of the
    /// key may show a Keychain prompt.
    @ObservationIgnored private var cachedKey: String?
    private let rateLimiter = VirusTotalClient.defaultRateLimiter()

    init() {
        refreshKeyState()
        #if DEBUG
        if DemoData.isEnabled { loadDemo() }
        #endif
    }

    /// `HECTOR_DEMO=1` (debug builds): sample data, and nothing on this Mac is scanned or looked up.
    private var isDemo: Bool {
        #if DEBUG
        DemoData.isEnabled
        #else
        false
        #endif
    }

    #if DEBUG
    private func loadDemo() {
        persistence = DemoData.persistenceReport
        includeAppleItems = true
        processes = DemoData.processSnapshot
        processFlags = DemoData.processFlags
        processesThroughHelper = true
        signatures = DemoData.signatures.mapValues { .analyzed($0) }
        virusTotal = DemoData.virusTotal.mapValues { .done($0) }
        quarantine = DemoData.quarantine
        hasAPIKey = true
        newPersistenceItems = [DemoData.selectedPersistenceItem]
    }
    #endif

    // MARK: - Persistence

    /// `askingForRootDetails` shows the password dialog to include what root's cron jobs, login
    /// hooks and SSH keys say; without it they are listed with their text hidden, unless the
    /// password was typed in the last five minutes.
    func scanPersistence(askingForRootDetails: Bool = false) async {
        guard !isScanningPersistence, !isDemo else { return }
        isScanningPersistence = true
        defer { isScanningPersistence = false }
        let includeApple = includeAppleItems
        let (report, issue, readBackgroundTasks, readPrivileged) = await Task.detached(priority: .userInitiated) {
            let (output, issue) = Self.backgroundTasksFromHelper()
            let (privileged, privilegedIssue) = Self.rootPersistenceFromHelper(asking: askingForRootDetails)
            let options = PersistenceScanner.Options(includeApple: includeApple, backgroundTaskOutput: output, privileged: privileged)
            return (PersistenceScanner().scan(options: options), issue ?? privilegedIssue, output != nil, privileged?.includesRootText)
        }.value
        persistence = report
        persistenceHelperIssue = issue
        persistenceThroughHelper = readPrivileged != nil
        rootDetailsHidden = readPrivileged == false
        let fresh = admitPersistence(report, readBackgroundTasks: readBackgroundTasks, readPrivileged: readPrivileged)
        let paths = report.items.filter { !$0.isInert }.compactMap(Self.codePath(of:))
        await analyzeSignatures(of: paths)
        let changed = admitPrograms(report)
        if !fresh.isEmpty { onNewPersistenceItems?(fresh) }
        if !changed.isEmpty { onChangedPersistenceItems?(changed) }
        lookUpAutomaticallyIfWanted(paths)
    }

    /// Records the scanned items as known and returns those never seen before. Each category is
    /// its own group, so the first scan that can read one (login items need the helper) takes
    /// what is there as known instead of announcing it. Apple's items are left out: the "Apple"
    /// switch would otherwise make them all look new.
    /// `readPrivileged`: `nil` without the helper's report, else whether it had root's text.
    private func admitPersistence(_ report: PersistenceReport, readBackgroundTasks: Bool, readPrivileged: Bool?) -> [PersistenceItem] {
        let candidates = report.items.filter { $0.scope != .apple && !$0.isInert }
        var fresh: Set<PersistenceItem.ID> = []
        for category in PersistenceItem.Category.allCases {
            if (category == .loginItem || category == .backgroundTask) && !readBackgroundTasks { continue }
            let items = candidates.filter { $0.category == category }
            if category == .browserExtension {
                fresh.formUnion(knownPersistence.admitBrowserExtensions(items, report: report))
                continue
            }
            // With the helper these categories also hold root's and other users' entries: a
            // group of its own, so the first such scan does not announce them all, and a scan
            // without the helper later does not either. Root's entries change name when their
            // text is shown or hidden: one more group, for the same reason.
            let suffix = PrivilegedPersistence.categories.contains(category) ? readPrivileged.map { $0 ? "+root-text" : "+root" } ?? "" : ""
            fresh.formUnion(knownPersistence.admit(items.map(\.id), group: category.rawValue + suffix))
        }
        knownPersistenceFile.save(knownPersistence)
        newPersistenceItems.formUnion(fresh)
        return candidates.filter { fresh.contains($0.id) }
    }

    /// Compares what each known item runs, and who signed it, with the last time it was seen.
    /// After the signatures are read.
    private func admitPrograms(_ report: PersistenceReport) -> [(item: PersistenceItem, changes: [String])] {
        let items = report.items.filter { $0.scope != .apple && !$0.isInert }
        var current: [PersistenceItem.ID: ProgramFingerprint] = [:]
        for item in items {
            current[item.id] = ProgramFingerprint(item, signature: signature(of: Self.codePath(of: item)))
        }
        let before = knownPrograms
        let changes = knownPrograms.admit(current)
        if knownPrograms != before { knownPrograms.save() }
        changedPersistenceItems.merge(changes) { $1 }
        return items.compactMap { item in changes[item.id].map { (item, $0) } }
    }

    /// Asks for each folder in turn, until one is cancelled, then reads again.
    func allowFolders(_ folders: [RefusedFolder]) async {
        var chosen: [RefusedFolder] = []
        for (index, folder) in folders.enumerated() {
            guard FolderPermission.ask(for: folder, step: index + 1, of: folders.count) else { break }
            chosen.append(folder)
        }
        guard !chosen.isEmpty else { return }
        stillClosedFolders = Set(chosen.filter(\.isClosed))
        // The persistence watch may have started a scan before the folder was allowed.
        while isScanningPersistence { try? await Task.sleep(for: .milliseconds(100)) }
        await scanPersistence()
    }

    func markPersistenceAsSeen() {
        newPersistenceItems = []
        changedPersistenceItems = [:]
    }

    /// The non-Apple paths among `paths`, looked up when the user asked for automatic lookups.
    private func lookUpAutomaticallyIfWanted(_ paths: [String]) {
        guard looksUpAutomatically, hasAPIKey, !quotaExhausted else { return }
        checkAllVirusTotal(paths: paths.filter { signature(of: $0)?.trustLevel != .apple })
    }

    /// Login items need root: the helper runs `sfltool dumpbtm` for the app.
    nonisolated private static func backgroundTasksFromHelper() -> (ToolOutput?, String?) {
        guard HelperClient.isInstalled else { return (nil, nil) }
        do {
            switch try HelperClient.sendChecked(.backgroundTasks, timeout: 30) {
            case .toolOutput(let text, let truncated):
                return (ToolOutput(output: text, truncated: truncated), nil)
            case .failure(let message):
                return (nil, message)
            default:
                return (nil, "Unexpected reply from the helper.")
            }
        } catch {
            return (nil, String(describing: error))
        }
    }

    /// What only root can read (crontabs, sudoers, other users' keys and shell files).
    nonisolated private static func rootPersistenceFromHelper(asking: Bool) -> (PrivilegedPersistence?, String?) {
        guard HelperClient.isInstalled else { return (nil, nil) }
        // A cancelled dialog still gets the report, without root's text.
        let authorization = asking ? try? HelperAuthorization.externalForm(for: .readRootPersistence)
                                   : HelperAuthorization.heldExternalForm(for: .readRootPersistence)
        do {
            switch try HelperClient.sendChecked(.rootPersistence(authorization: authorization), timeout: 30) {
            case .rootPersistence(let report): return (report, nil)
            case .failure(let message): return (nil, message)
            default: return (nil, "Unexpected reply from the helper.")
            }
        } catch {
            return (nil, String(describing: error))
        }
    }

    /// The code a persistence item runs, as a path to analyze.
    nonisolated static func codePath(of item: PersistenceItem) -> String? {
        guard let path = item.executablePath ?? item.owningBundlePath, path.hasPrefix("/") else { return nil }
        return path
    }

    // MARK: - Processes

    func refreshProcesses() async {
        guard !isLoadingProcesses, !isDemo else { return }
        isLoadingProcesses = true
        defer { isLoadingProcesses = false }
        let (snapshot, throughHelper, flags) = await Task.detached(priority: .userInitiated) {
            var snapshot: ProcessSnapshot?
            if HelperClient.isInstalled, case .processes(let fromHelper)? = try? HelperClient.sendChecked(.processes, timeout: 10) {
                snapshot = fromHelper.fillingUsage()
            }
            let result = snapshot ?? ProcessCollector().snapshot()
            let flags = Dictionary(uniqueKeysWithValues: result.processes.map {
                ($0.pid, ProcessFlag.flags(forExecutable: $0.executablePath))
            })
            return (result, snapshot != nil, flags)
        }.value
        processes = snapshot
        processesThroughHelper = throughHelper
        processFlags = flags
        await analyzeSignatures(of: snapshot.processes.compactMap(\.executablePath))
        lookUpAutomaticallyIfWanted(snapshot.processes.filter { !$0.isAppleSystemCode }.compactMap(\.executablePath))
    }

    func quarantineInfo(for process: RunningProcess) -> QuarantineInfo? {
        let key = process.appBundlePath ?? process.executablePath ?? ""
        if let cached = quarantine[key] { return cached }
        let info = Quarantine.info(for: process)
        quarantine[key] = info
        return info
    }

    // MARK: - Signatures

    /// Analyzes the paths not analyzed yet, or whose file changed since, a batch at a time so the
    /// lists fill in progressively.
    func analyzeSignatures(of paths: [String]) async {
        var seen = Set<String>()
        let unique = paths.filter { seen.insert($0).inserted }
        let current = await Task.detached(priority: .utility) {
            unique.reduce(into: [String: FileStamp]()) { $0[$1] = FileStamp(path: $1) }
        }.value
        // The demo's paths are made up: what it says about them stays.
        let pending = unique.filter { signatures[$0] == nil || (!isDemo && stamps[$0] != current[$0]) }
        for path in pending {
            // What was known is about the previous file.
            if signatures[path] != nil, virusTotal[path] != .checking { virusTotal[path] = nil }
            signatures[path] = .analyzing
            stamps[path] = current[path]
        }
        let batchSize = 24
        for start in stride(from: 0, to: pending.count, by: batchSize) {
            let batch = Array(pending[start..<min(start + batchSize, pending.count)])
            let results = await Task.detached(priority: .utility) {
                batch.map { path -> (String, SignatureState) in
                    do {
                        return (path, .analyzed(try CodeSignature.analyze(URL(fileURLWithPath: path))))
                    } catch {
                        return (path, .failed(String(describing: error)))
                    }
                }
            }.value
            for (path, state) in results { signatures[path] = state }
        }
    }

    func signature(of path: String?) -> CodeSignatureInfo? {
        guard let path, case .analyzed(let info)? = signatures[path] else { return nil }
        return info
    }

    // MARK: - VirusTotal

    /// Looks up one file. Only its SHA-256 leaves this Mac.
    ///
    /// Without an API key, or when VirusTotal refuses the key (rejected, or its quota spent), the
    /// file's page on virustotal.com opens in the browser instead: the same hash, without the API.
    func checkVirusTotal(path: String, refresh: Bool = false) async {
        guard virusTotal[path] != .checking, !isDemo else { return }
        guard hasAPIKey else {
            await openVirusTotalPage(path: path)
            return
        }
        guard let client = makeClient(reportingTo: path) else { return }
        await lookUp(path: path, client: client, refresh: refresh, opensPageWhenRefused: true)
    }

    /// Opens the file's VirusTotal page in the browser. Only the SHA-256 is in the address.
    func openVirusTotalPage(path: String) async {
        let target = FileHash.hashTarget(for: URL(fileURLWithPath: path), signature: signature(of: path))
        let hash = await Task.detached(priority: .userInitiated) { try? FileHash.sha256(of: target) }.value
        guard let hash else {
            virusTotal[path] = .failed("Could not read \(target.lastPathComponent) to compute its SHA-256.")
            return
        }
        NSWorkspace.shared.open(VirusTotalClient.permalink(for: hash))
    }

    /// Looks up every path without a result yet, one after the other within the free-tier limits.
    func checkAllVirusTotal(paths: [String]) {
        guard !isCheckingAll, let client = makeClient(reportingTo: nil) else { return }
        var seen = Set<String>()
        let pending = paths.filter { path in
            guard seen.insert(path).inserted else { return false }
            if case .done? = virusTotal[path] { return false }
            return virusTotal[path] != .checking
        }
        guard !pending.isEmpty else { return }
        isCheckingAll = true
        virusTotalTask = Task {
            defer { isCheckingAll = false }
            for path in pending {
                if Task.isCancelled { break }
                await lookUp(path: path, client: client, refresh: false, opensPageWhenRefused: false)
                // The daily quota is gone: the rest would fail the same way.
                if quotaExhausted { break }
            }
        }
    }

    func cancelVirusTotal() {
        virusTotalTask?.cancel()
        virusTotalTask = nil
        for (path, state) in virusTotal where state == .checking { virusTotal[path] = nil }
        isCheckingAll = false
    }

    private func makeClient(reportingTo path: String?) -> VirusTotalClient? {
        guard !isDemo else { return nil }
        do {
            if cachedKey == nil { cachedKey = try keyStore.read() }
            guard let key = cachedKey else {
                if let path { virusTotal[path] = .failed("Add your VirusTotal API key in Settings first.") }
                keyMessage = "Add your VirusTotal API key to look files up."
                return nil
            }
            return try VirusTotalClient(apiKey: key, rateLimiter: rateLimiter)
        } catch {
            if let path { virusTotal[path] = .failed(String(describing: error)) }
            keyMessage = String(describing: error)
            return nil
        }
    }

    /// `opensPageWhenRefused`: for a lookup the user asked for by itself, open the file's page on
    /// virustotal.com when the API refuses the key (never for "Check all", which would open dozens).
    private func lookUp(path: String, client: VirusTotalClient, refresh: Bool, opensPageWhenRefused: Bool) async {
        virusTotal[path] = .checking
        let target = FileHash.hashTarget(for: URL(fileURLWithPath: path), signature: signature(of: path))
        do {
            // Not detached, so cancelling "Check all" also stops a lookup waiting for a free slot.
            // The client is nonisolated: hashing and the request run off the main actor.
            let lookup = try await client.lookup(fileAt: target, refresh: refresh)
            virusTotal[path] = .done(lookup)
            quotaExhausted = false
        } catch is CancellationError {
            virusTotal[path] = nil
        } catch let error as VirusTotalError {
            var refused = false
            switch error {
            case .dailyQuotaExhausted, .rateLimited:
                quotaExhausted = true
                refused = true
            case .invalidAPIKey:
                refused = true
            default: break
            }
            if refused && opensPageWhenRefused {
                virusTotal[path] = .failed(error.description + " Its page on virustotal.com was opened in your browser instead.")
                await openVirusTotalPage(path: path)
            } else {
                virusTotal[path] = .failed(error.description)
            }
        } catch {
            virusTotal[path] = .failed(String(describing: error))
        }
    }

    // MARK: - API key

    func refreshKeyState() {
        do {
            hasAPIKey = try keyStore.exists()
        } catch {
            hasAPIKey = false
            keyMessage = String(describing: error)
        }
    }

    /// Stores the key; returns `true` when it was saved.
    @discardableResult
    func saveKey(_ key: String) -> Bool {
        do {
            try keyStore.save(key)
            cachedKey = nil
            keyMessage = nil
            refreshKeyState()
            // Earlier "add your key" failures can now be retried.
            for (path, state) in virusTotal {
                if case .failed = state { virusTotal[path] = nil }
            }
            return true
        } catch {
            keyMessage = String(describing: error)
            return false
        }
    }

    func deleteKey() {
        do {
            try keyStore.delete()
            cachedKey = nil
            keyMessage = nil
        } catch {
            keyMessage = String(describing: error)
        }
        refreshKeyState()
    }
}

// MARK: - What needs a look

extension SecurityController {
    /// Persistence items with a note, the same count in the sidebar and on the screen.
    var persistenceToReview: Int { persistence?.items.filter { !$0.notes.isEmpty }.count ?? 0 }

    /// Processes with at least one flag.
    var flaggedProcessCount: Int { processFlags.values.filter { !$0.isEmpty }.count }
}
