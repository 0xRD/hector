import Darwin
import Foundation
import HectorCore

let version = HectorVersion.current

let usage = """
hector \(version): see which processes talk to which destinations, block destinations system-wide.

USAGE
  hector connections [--json] [--all] [--resolve] [--asn] [--db PATH] [--asn-db PATH]
      List open internet connections grouped by app. Run with sudo to include other users' processes.
      --all       also show listening and unconnected sockets
      --resolve   reverse-resolve remote addresses (slower)
      --asn       add the network (autonomous system) of each address; needs `geo update --asn`

  hector geo update [--asn]             Download the DB-IP country database (monthly, CC BY 4.0);
                                         with --asn, the DB-IP network names database instead
  hector geo lookup IP... [--db PATH]   Country of one or more addresses
  hector geo asn IP... [--asn-db PATH]  Network (AS number and organization) of one or more addresses
  hector geo ranges CC [--db PATH] [--count]
                                         Networks of a country (ISO code such as CN or RU)

  hector rules example                  Print an example blocklist file
  hector rules check FILE [--db PATH]   Validate a blocklist and show what it would block
  hector rules render FILE --out DIR [--db PATH] [--hosts PATH]
      Write the pf ruleset, pf tables and the resulting hosts file into DIR.
      Nothing on the system is changed: this is what the privileged helper will apply.
      Both take --fetch-lists (download the subscribed hosts lists now) or --lists-dir DIR
      (read them from DIR/ID.txt); without either, hosts lists are left out.
      "allowedDomains": ["example.com"] is the allowlist: it wins over everything in /etc/hosts.
      An entry unblocks that name and the names below it in hosts lists, and overrides your own
      domain rules for that exact name. check and render show what each entry overrides.

  hector lists [--json]                 Hosts lists catalog, subscriptions and the helper's copies
  hector lists refresh                  Ask the helper to download the subscribed lists now
  hector lists fetch ID [--out FILE]    Download and validate one list as you (nothing is applied)
  hector lists parse FILE [--print]     Parse a local hosts file with the helper's rules
      Subscribe with "hostsLists": ["stevenblack-unified", "easyprivacy"] in a blocklist file.

  hector helper status                  State of the privileged helper and of pf
  hector helper apply FILE              Enforce a blocklist (system-wide, through the helper)
  hector helper flush                   Remove every Hector rule
      All helper commands accept --socket PATH. Install the helper from Hector.app, or with
      sudo hectord install.

  hector sign PATH... [--json]          Code signature of files or app bundles: trust level, team ID,
                                         notarization, hardened runtime, SHA-256. Nothing is executed.
  hector vt PATH... [--json] [--refresh]
      Look up the SHA-256 of files on VirusTotal (hash only: files are never uploaded).
      Results are cached for 7 days (1 day for unknown files); free tier: 4 lookups/min, 500/day.
  hector vt key set                     Store your VirusTotal API key in the Keychain (read from stdin)
  hector vt key delete                  Remove it

  hector persistence [--json] [--include-apple] [--root-details] [--category NAME[,NAME]]
      List what is configured to run automatically: launch agents and daemons, login items,
      cron and at jobs, periodic scripts, login hooks, shell startup files, authorized SSH keys,
      sudo rules, PAM, authorization plugins, system and kernel extensions, profiles, browser
      extensions. Nothing found is executed. Login items and what only root can read (other
      users' crontabs, keys and shell files, sudoers) come from the helper when it is installed.
      Root's cron commands, login hooks and key comments are hidden unless --root-details is
      given, which asks for an administrator's password (or run with sudo).

  hector processes [--json] [--flagged] [--listening] [--tree]
      Running processes with their parent, user, CPU, memory, path and connections. Through the
      helper when it is installed (arguments of every user), else your own processes in full and
      the others in part.
      --flagged   only processes running from a temporary, Downloads or hidden folder, or whose
                  executable was deleted
      --listening only processes other machines can connect to
      --tree      indent children under their parent

  hector checkup [--json]
      Review this Mac's security settings: SIP, Gatekeeper, XProtect, FileVault, firewall,
      automatic updates, sharing services, automatic login, guest account, MDM enrollment.
      Each finding comes with how to fix it. Read-only: nothing is changed, no password asked.

  hector taps [--json]
      Event taps that receive keystrokes (as ReiKey lists them): the app that installed each tap,
      whether it is active (can change or drop keys) or listen-only, system-wide or for one app,
      and its code signature. Needs no permission.

  hector devices [--json] [--watch]
      Cameras and audio inputs, whether they are in use, and which processes record audio.
      --watch     print each change (on, off, app started or stopped) until Ctrl-C
      Nothing is opened: no camera or microphone permission is asked. The app using a camera
      comes from Control Center's indicator log, readable without a permission.

  hector version | help

Default GeoIP database: \(GeoIPUpdater.defaultDatabaseURL.path)
Default network names database: \(ASNUpdater.defaultDatabaseURL.path)
"""

// MARK: - Argument helpers

struct Arguments {
    var positional: [String] = []
    var flags: Set<String> = []
    var options: [String: String] = [:]

    init(_ raw: ArraySlice<String>, valueOptions: Set<String>) throws {
        var iterator = raw.makeIterator()
        while let arg = iterator.next() {
            if valueOptions.contains(arg) {
                guard let value = iterator.next() else { throw CLIError("\(arg) needs a value.") }
                options[arg] = value
            } else if arg.hasPrefix("--") {
                flags.insert(arg)
            } else {
                positional.append(arg)
            }
        }
    }
}

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func loadGeo(_ args: Arguments, required: Bool) throws -> GeoIPDatabase? {
    let url = args.options["--db"].map { URL(fileURLWithPath: $0) } ?? GeoIPUpdater.defaultDatabaseURL
    guard FileManager.default.fileExists(atPath: url.path) else {
        if required { throw CLIError("No GeoIP database at \(url.path). Run `hector geo update` first.") }
        return nil
    }
    return try GeoIPDatabase(contentsOf: url)
}

func loadASN(_ args: Arguments, required: Bool) throws -> ASNDatabase? {
    let url = args.options["--asn-db"].map { URL(fileURLWithPath: $0) } ?? ASNUpdater.defaultDatabaseURL
    guard FileManager.default.fileExists(atPath: url.path) else {
        if required { throw CLIError("No network names database at \(url.path). Run `hector geo update --asn` first.") }
        return nil
    }
    return try ASNDatabase(contentsOf: url)
}

/// Cuts `s` to `width` characters, ending with an ellipsis when it was longer.
func clip(_ s: String, _ width: Int) -> String {
    s.count <= width ? s : String(s.prefix(width - 1)) + "…"
}

func endpoint(_ address: IPAddress?, _ port: UInt16) -> String {
    guard let address else { return "*:\(port)" }
    return address.isV4 ? "\(address):\(port)" : "[\(address)]:\(port)"
}

/// Pads a table cell to `width`; a longer value keeps one space so it never runs into the next.
func pad(_ s: String, _ width: Int) -> String {
    s.count >= width ? s + " " : s + String(repeating: " ", count: width - s.count)
}

// MARK: - Reverse DNS

final class ReverseResolver: @unchecked Sendable {
    private var names: [IPAddress: String] = [:]
    private let lock = NSLock()

    func resolve(_ addresses: [IPAddress]) {
        let unique = Array(Set(addresses))
        DispatchQueue.concurrentPerform(iterations: unique.count) { index in
            let address = unique[index]
            if let name = ReverseDNS.lookup(address) {
                lock.withLock { names[address] = name }
            }
        }
    }

    func name(for address: IPAddress?) -> String? {
        guard let address else { return nil }
        return lock.withLock { names[address] }
    }
}

// MARK: - Commands

func connections(_ args: Arguments) throws {
    let snapshot = SocketCollector(includeUnconnected: args.flags.contains("--all")).snapshot()

    if args.flags.contains("--json") {
        print(String(decoding: try JSONEncoder.hector.encode(snapshot), as: UTF8.self))
        return
    }
    let geo = try loadGeo(args, required: false)
    var asn: ASNDatabase?
    if args.flags.contains("--asn") { asn = try loadASN(args, required: true) }

    let resolver = ReverseResolver()
    if args.flags.contains("--resolve") {
        resolver.resolve(snapshot.processes.flatMap { $0.sockets.compactMap(\.remoteAddress) })
    }

    // Group helpers under their app: Chrome's renderer and GPU helpers show as "Google Chrome".
    let groups = Dictionary(grouping: snapshot.processes) {
        $0.process.appBundleIdentifier ?? $0.process.executablePath ?? $0.process.name
    }
    let ordered = groups.values.sorted {
        $0[0].process.displayName.localizedCaseInsensitiveCompare($1[0].process.displayName) == .orderedAscending
    }

    for group in ordered {
        let first = group[0].process
        let pids = group.map { String($0.process.pid) }.joined(separator: ", ")
        let identity = first.appBundleIdentifier ?? first.executablePath ?? ""
        print("\(first.displayName)  \(identity)  (pid \(pids))")
        let rows = group.flatMap { entry in entry.sockets.map { (entry.process, $0) } }
            .sorted { ($0.1.remoteAddress?.description ?? "") < ($1.1.remoteAddress?.description ?? "") }
        for (index, (process, socket)) in rows.enumerated() {
            let branch = index == rows.count - 1 ? "└" : "├"
            let country = socket.remoteAddress.flatMap { geo?.country(for: $0) } ?? (socket.remoteAddress?.isLocalOrPrivate == true ? "lan" : "--")
            var line = "  \(branch) \(pad(socket.transport.rawValue, 4))"
                + pad(endpoint(socket.remoteAddress, socket.remotePort), 44)
                + pad(country, 5)
                + pad(socket.tcpState ?? "", 13)
            if let asn {
                let owner = socket.remoteAddress.flatMap { asn.owner(for: $0) }?.label ?? ""
                line += pad(clip(owner, 34), 36)
            }
            if group.count > 1 { line += process.name }
            if let name = resolver.name(for: socket.remoteAddress) { line += "  \(name)" }
            print(line)
        }
        print("")
    }

    var summary = "\(snapshot.processes.count) processes, \(snapshot.socketCount) sockets."
    if snapshot.unreadableProcessCount > 0 && geteuid() != 0 {
        summary += " \(snapshot.unreadableProcessCount) processes belong to other users: run with sudo to include them."
    }
    if geo == nil {
        summary += " No GeoIP database: run `hector geo update` to see countries."
    }
    print(summary)
}

func geo(_ args: Arguments) async throws {
    guard let sub = args.positional.first else { throw CLIError("Missing geo subcommand.\n\n\(usage)") }
    switch sub {
    case "update" where args.flags.contains("--asn"):
        print("Downloading the DB-IP network names database…")
        let source = try await ASNUpdater.update()
        let db = try ASNDatabase(contentsOf: ASNUpdater.defaultDatabaseURL)
        print("Installed \(source.lastPathComponent): \(db.rangeCount) ranges, \(db.networkCount) networks.")
        print("Saved to \(ASNUpdater.defaultDatabaseURL.path)")
        print(ASNUpdater.attribution)
    case "update":
        print("Downloading the DB-IP country database…")
        let source = try await GeoIPUpdater.update()
        let db = try GeoIPDatabase(contentsOf: GeoIPUpdater.defaultDatabaseURL)
        print("Installed \(source.lastPathComponent): \(db.rangeCount) ranges, \(db.countries.count) countries.")
        print("Saved to \(GeoIPUpdater.defaultDatabaseURL.path)")
        print(GeoIPUpdater.attribution)
    case "lookup":
        let db = try loadGeo(args, required: true)!
        let ips = args.positional.dropFirst()
        guard !ips.isEmpty else { throw CLIError("Give at least one IP address.") }
        for raw in ips {
            guard let ip = IPAddress(raw) else { throw CLIError("Not an IP address: \(raw)") }
            print("\(ip)\t\(db.country(for: ip) ?? (ip.isLocalOrPrivate ? "private" : "unknown"))")
        }
    case "asn":
        let db = try loadASN(args, required: true)!
        let ips = args.positional.dropFirst()
        guard !ips.isEmpty else { throw CLIError("Give at least one IP address.") }
        for raw in ips {
            guard let ip = IPAddress(raw) else { throw CLIError("Not an IP address: \(raw)") }
            print("\(ip)\t\(db.owner(for: ip)?.label ?? (ip.isLocalOrPrivate ? "private" : "unknown"))")
        }
    case "ranges":
        let db = try loadGeo(args, required: true)!
        guard args.positional.count == 2 else { throw CLIError("Give one ISO country code, e.g. `hector geo ranges CN`.") }
        let networks = db.networks(for: args.positional[1])
        guard !networks.isEmpty else { throw CLIError("No range for \(args.positional[1].uppercased()).") }
        if args.flags.contains("--count") {
            let v4 = networks.filter(\.network.isV4).count
            print("\(networks.count) networks (\(v4) IPv4, \(networks.count - v4) IPv6)")
        } else {
            networks.forEach { print($0) }
        }
    default:
        throw CLIError("Unknown geo subcommand: \(sub)")
    }
}

func rules(_ args: Arguments) async throws {
    guard let sub = args.positional.first else { throw CLIError("Missing rules subcommand.\n\n\(usage)") }
    switch sub {
    case "example":
        let example = Blocklist(rules: [
            Rule(target: RuleTarget("doubleclick.net")!, note: "Google ads"),
            Rule(target: RuleTarget("*.hotjar.com")!, note: "Session recording"),
            Rule(target: RuleTarget("203.0.113.0/24")!, note: "Documentation range (TEST-NET-3)"),
            Rule(target: RuleTarget("198.51.100.17")!, isEnabled: false, note: "Disabled rules are kept but not applied"),
        ], blockedCountries: [], hostsLists: [], allowedDomains: ["t.co"])
        print(String(decoding: try JSONEncoder.hector.encode(example), as: UTF8.self))
    case "check", "render":
        guard args.positional.count == 2 else { throw CLIError("Give one blocklist file.") }
        let blocklist = try Blocklist.load(from: URL(fileURLWithPath: args.positional[1]))
        try HelperLimits.validate(blocklist)
        let lists = try await listsForRules(blocklist, args)
        let compiled = RuleCompiler.compile(blocklist, geo: try loadGeo(args, required: false), lists: lists)
        let countries = blocklist.blockedCountries.isEmpty ? "none" : blocklist.blockedCountries.sorted().joined(separator: ", ")
        let subscribed = blocklist.hostsLists.sorted().map { id in
            compiled.listDomainCounts[id].map { "\(id) (\(Display.count($0)) domains)" } ?? id
        }
        print("""
        Rules: \(blocklist.rules.count) (\(blocklist.rules.filter(\.isEnabled).count) enabled)
        Blocked countries: \(countries)
        Hosts lists: \(subscribed.isEmpty ? "none" : subscribed.joined(separator: ", "))
        pf <\(PFAnchor.blockTable)>: \(compiled.blockTable.count) networks
        pf <\(PFAnchor.geoTable)>: \(compiled.geoTable.count) networks
        /etc/hosts: \(Display.count(compiled.hostsDomains.count + compiled.listDomains.count)) domains (\(Display.count(compiled.hostsDomains.count)) personal + \(Display.count(compiled.listDomains.count)) from lists)
        """)
        printAllowlistEffects(compiled, blocklist: blocklist, listsIncluded: !lists.isEmpty)
        compiled.warnings.forEach { print("warning: \($0)") }
        guard sub == "render" else { return }

        guard let outPath = args.options["--out"] else { throw CLIError("render needs --out DIR.") }
        let out = URL(fileURLWithPath: outPath, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let hostsPath = args.options["--hosts"] ?? "/etc/hosts"
        let currentHosts = try HostsFile.read(URL(fileURLWithPath: hostsPath))
        let ruleset = out.appending(path: "netbite.pf.conf")
        try PFAnchor.ruleset(tableDirectory: out.path).write(to: ruleset, atomically: true, encoding: .utf8)
        try PFAnchor.tableFile(compiled.blockTable).write(to: out.appending(path: "\(PFAnchor.blockTable).table"), atomically: true, encoding: .utf8)
        try PFAnchor.tableFile(compiled.geoTable).write(to: out.appending(path: "\(PFAnchor.geoTable).table"), atomically: true, encoding: .utf8)
        try HostsFile.render(existing: currentHosts, domains: compiled.hostsDomains, listDomains: compiled.listDomains).write(to: out.appending(path: "hosts"), options: .atomic)
        print("\nWrote \(out.path)/{netbite.pf.conf, \(PFAnchor.blockTable).table, \(PFAnchor.geoTable).table, hosts}")
        print("The helper would then run:")
        PFAnchor.applyCommands(rulesetPath: ruleset.path).forEach { print("  " + $0.joined(separator: " ")) }
        print("  install \(out.path)/hosts as \(hostsPath), then: dscacheutil -flushcache; killall -HUP mDNSResponder")
    default:
        throw CLIError("Unknown rules subcommand: \(sub)")
    }
}

/// The allowlist part of `rules check` and `rules render`: what each entry kept out of /etc/hosts.
/// The allowlist wins over everything, the user's own domain rules included, so overridden rules
/// are named.
func printAllowlistEffects(_ compiled: CompiledBlocklist, blocklist: Blocklist, listsIncluded: Bool) {
    guard !compiled.allowlistEffects.isEmpty else { return }
    let entries = compiled.allowlistEffects.count
    print("Allowlist: \(entries) entr\(entries == 1 ? "y" : "ies"), \(Display.count(compiled.allowlistRemovedCount)) names kept out of /etc/hosts"
        + (listsIncluded || blocklist.hostsLists.isEmpty ? "" : " (hosts lists not included)"))
    let targets = Dictionary(blocklist.rules.map { ($0.id, $0.target.description) }, uniquingKeysWith: { first, _ in first })
    var idle = 0
    for effect in compiled.allowlistEffects {
        guard effect.listDomainsRemoved > 0 || !effect.overriddenRules.isEmpty else {
            idle += 1
            continue
        }
        var parts: [String] = []
        if effect.listDomainsRemoved > 0 {
            let names = effect.listDomainsRemoved
            parts.append("\(Display.count(names)) list name\(names == 1 ? "" : "s") unblocked")
        }
        if !effect.overriddenRules.isEmpty {
            let rules = effect.overriddenRules.compactMap { targets[$0] }
            parts.append("overrides your rule\(rules.count == 1 ? "" : "s") \(rules.joined(separator: ", "))")
        }
        print("  allow \(effect.domain): \(parts.joined(separator: "; "))")
    }
    if idle > 0 {
        print("  \(idle) \(idle == 1 ? "entry unblocks" : "entries unblock") nothing at the moment.")
    }
}

func helper(_ args: Arguments) throws {
    guard let sub = args.positional.first else { throw CLIError("Missing helper subcommand.\n\n\(usage)") }
    let socket = args.options["--socket"] ?? HelperPaths.socket
    // Changes need an administrator's approval (system dialog) unless we already run as root.
    func authorization() throws -> Data {
        geteuid() == 0 ? Data() : try HelperAuthorization.externalForm()
    }
    let request: HelperRequest
    switch sub {
    case "status": request = .status
    case "flush": request = .flush(authorization: try authorization())
    case "apply":
        guard args.positional.count == 2 else { throw CLIError("Give one blocklist file.") }
        let blocklist = try Blocklist.load(from: URL(fileURLWithPath: args.positional[1]))
        request = .apply(blocklist, authorization: try authorization())
    default: throw CLIError("Unknown helper subcommand: \(sub)")
    }
    // An apply is checked against the helper's version first: an older helper ignores the allowlist.
    let response = sub == "apply" ? try HelperClient.sendChecked(request, socketPath: socket)
                                  : try HelperClient.send(request, socketPath: socket)
    switch response {
    case .status(let status):
        // Personal rules and list domains, counted apart and added up (older helpers only send the first).
        let personal = "\(Display.count(status.hostsDomainCount)) personal"
        let hosts = status.listDomainCount.map {
            "\(Display.count(status.hostsDomainCount + $0)) domains (\(personal) + \(Display.count($0)) from lists)"
        } ?? "\(personal) domains"
        print("""
        Helper \(status.version) · pf \(status.pfEnabled ? "enabled" : "disabled") · Netbite anchor \(status.anchorLoaded ? "loaded" : "empty")
        Applied: \(status.appliedAt.map { Display.dateTime($0) } ?? "never")
        pf <\(PFAnchor.blockTable)>: \(status.blockTableCount) networks · <\(PFAnchor.geoTable)>: \(status.geoTableCount) networks · /etc/hosts: \(hosts)
        Blocked countries: \(status.blocklist.map { $0.blockedCountries.sorted().joined(separator: ", ") }.flatMap { $0.isEmpty ? nil : $0 } ?? "none")
        """)
        if let downloaded = status.countriesDownloadedAt { print("Country database: downloaded \(Display.dateTime(downloaded))") }
        if let listDomains = status.listDomainCount {
            let subscribed = status.blocklist?.hostsLists.sorted() ?? []
            print("Hosts lists: \(subscribed.isEmpty ? "none" : subscribed.joined(separator: ", ")) · \(Display.count(listDomains)) domains (`hector lists` for details)")
        }
        let allowed = status.blocklist?.allowedDomains.count ?? 0
        if let removed = status.allowlistRemovedCount {
            if allowed > 0 {
                print("Allowlist: \(allowed) entr\(allowed == 1 ? "y" : "ies") · \(Display.count(removed)) names kept out of /etc/hosts")
            }
        } else {
            print("Allowlist: not supported by this helper; update it from Hector → Blocklists")
        }
        status.warnings.forEach { print("warning: \($0)") }
        if let info = try? HelperClient.info(socketPath: socket) {
            let sandbox = info.sandboxed.map { $0 ? " · sandboxed" : " · not sandboxed (see the helper log)" } ?? ""
            print("Protocol \(info.protocolVersion)" + sandbox + (info.isOutdated ? " · older than this CLI: update the helper from Hector → Blocklists" : ""))
        }
    case .snapshot, .processes, .toolOutput, .hello, .rootPersistence:
        print("Unexpected reply.")
    case .failure(let message):
        throw CLIError(message)
    }
}

// MARK: - Entry point

let argv = CommandLine.arguments.dropFirst()
LegacyMigration.run()
do {
    let command = argv.first ?? "help"
    let args = try Arguments(argv.dropFirst(), valueOptions: ["--db", "--asn-db", "--out", "--hosts", "--socket", "--lists-dir"])
    switch command {
    case "connections", "conn": try connections(args)
    case "geo": try await geo(args)
    case "rules": try await rules(args)
    case "lists": try await lists(args)
    case "helper": try helper(args)
    case "sign", "vt": try await security(command, args)
    case "persistence": try persistence(Arguments(argv.dropFirst(), valueOptions: ["--category", "--socket"]))
    case "processes", "ps": try processes(Arguments(argv.dropFirst(), valueOptions: ["--socket"]))
    case "checkup": try checkup(args)
    case "taps": try taps(args)
    case "devices": try await devices(args)
    case "version", "--version": print("hector \(version)")
    case "help", "--help", "-h": print(usage)
    default: throw CLIError("Unknown command: \(command)\n\n\(usage)")
    }
} catch {
    FileHandle.standardError.write(Data("hector: \(error)\n".utf8))
    exit(1)
}
