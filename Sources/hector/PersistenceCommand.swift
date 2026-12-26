import Darwin
import Foundation
import HectorCore

/// `hector persistence [--json] [--include-apple] [--root-details] [--category NAME[,NAME…]]`
func persistence(_ args: Arguments) throws {
    var categories: Set<PersistenceItem.Category>?
    if let names = args.options["--category"] {
        categories = try Set(names.split(separator: ",").map { try category(named: String($0)) })
    }
    let report = PersistenceScanner().scan(options: .init(includeApple: args.flags.contains("--include-apple"),
                                                           categories: categories,
                                                           backgroundTaskOutput: backgroundTasksFromHelper(args),
                                                           privileged: rootPersistenceFromHelper(args)))

    if args.flags.contains("--json") {
        print(String(decoding: try JSONEncoder.hector.encode(report), as: UTF8.self))
        return
    }

    for category in PersistenceItem.Category.allCases {
        let items = report.items(in: category)
        guard !items.isEmpty else { continue }
        print("\(category.title) (\(items.count))")
        // Labels, paths and notes come from files anyone may have written: no control character
        // reaches the terminal, where it could erase or rewrite the lines above.
        let shown = PersistenceParsers.displayable
        for item in items {
            print("  " + pad(item.scope.rawValue, 7) + pad(clipped(shown(item.label, 1_000), 43), 44) + " " + pad(flags(item), 18)
                  + shown(item.executablePath ?? item.configurationPath ?? "", 1_000))
            if let inert = item.details["inert"] { print("  " + String(repeating: " ", count: 7) + "  inert: \(shown(inert, 1_000))") }
            if let launcher = item.details["launcher"] { print("  " + String(repeating: " ", count: 7) + "  started through \(shown(launcher, 1_000))") }
            for note in item.notes { print("  " + String(repeating: " ", count: 7) + "! \(shown(note, 1_000))") }
        }
        print("")
    }

    let counts = PersistenceItem.Category.allCases.compactMap { category -> String? in
        let count = report.items(in: category).count
        return count > 0 ? "\(count) \(category.title.lowercased())" : nil
    }
    let flagged = report.items.filter { !$0.notes.isEmpty }.count
    print("\(report.items.count) items" + (counts.isEmpty ? "" : ": " + counts.joined(separator: ", ")) + ".")
    print("\(flagged) with notes. Scanned in \(String(format: "%.1f", report.duration)) s.")
    for source in report.sources {
        for note in source.notes { print("\(source.name): \(PersistenceParsers.displayable(note))") }
    }
    let refused = report.refusedFolders
    for folder in refused {
        print("\(folder.owner): not read, macOS keeps \(PersistenceParsers.displayable(folder.path)) closed. Its extensions are missing above.")
    }
    // macOS judges a command-line tool by the app it was started from.
    if !refused.isEmpty { print(FolderAccess.current.advice(for: "your terminal app")) }
    if !args.flags.contains("--include-apple") {
        print("Apple's own items are hidden; add --include-apple to list them.")
    }
}

/// Login items need root: ask the helper for `sfltool dumpbtm` when it runs and we do not.
/// `nil` lets the scanner report that the helper is needed.
private func backgroundTasksFromHelper(_ args: Arguments) -> ToolOutput? {
    let socket = args.options["--socket"] ?? HelperPaths.socket
    guard geteuid() != 0, FileManager.default.fileExists(atPath: socket),
          case .toolOutput(let text, let truncated)? = try? HelperClient.sendChecked(.backgroundTasks, socketPath: socket, timeout: 30)
    else { return nil }
    return ToolOutput(output: text, truncated: truncated)
}

/// What only root can read, from the helper when it runs and we are not root (as root the scanner
/// reads those places itself). `nil` lets the scanner say what is missing.
private func rootPersistenceFromHelper(_ args: Arguments) -> PrivilegedPersistence? {
    let socket = args.options["--socket"] ?? HelperPaths.socket
    guard geteuid() != 0, FileManager.default.fileExists(atPath: socket) else { return nil }
    // Root's cron commands, login hooks and key comments need the password dialog.
    let authorization = args.flags.contains("--root-details") ? try? HelperAuthorization.externalForm(for: .readRootPersistence) : nil
    guard case .rootPersistence(let report)? = try? HelperClient.sendChecked(.rootPersistence(authorization: authorization),
                                                                            socketPath: socket, timeout: 30) else { return nil }
    return report
}

/// "launch-agents", "LaunchAgent" and "launchagent" all name `.launchAgent`.
private func category(named raw: String) throws -> PersistenceItem.Category {
    func normalized(_ s: String) -> String {
        var s = s.lowercased().filter { $0.isLetter }
        if s.hasSuffix("s") { s.removeLast() }
        return s
    }
    let wanted = normalized(raw)
    guard let match = PersistenceItem.Category.allCases.first(where: { normalized($0.rawValue) == wanted }) else {
        let names = PersistenceItem.Category.allCases.map(\.rawValue).joined(separator: ", ")
        throw CLIError("Unknown category: \(raw). Use one of: \(names)")
    }
    return match
}

/// Long labels (cron commands, extension names) would push every other column out of line.
private func clipped(_ s: String, _ width: Int) -> String {
    s.count <= width ? s : String(s.prefix(width - 1)) + "…"
}

private func flags(_ item: PersistenceItem) -> String {
    var flags: [String] = []
    if item.runAtLoad == true { flags.append("load") }
    if item.keepAlive == true { flags.append("keepalive") }
    if item.isDisabled == true { flags.append("disabled") }
    if let version = item.version, flags.isEmpty { flags.append(version) }
    return flags.joined(separator: ",")
}
