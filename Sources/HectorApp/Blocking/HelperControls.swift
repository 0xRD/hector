import HectorCore
import SwiftUI

// Everything on the Blocklists screen that manages the helper itself (install, update, remove)
// rather than what it blocks. Kept apart so it can move to Settings as one piece.

/// Shown above the tabs only when the helper needs something: missing, silent, out of date, or
/// reporting a warning.
struct HelperNotice: View {
    @Environment(BlockingController.self) private var blocking

    var body: some View {
        switch blocking.helper {
        case .checking:
            EmptyView()
        case .notInstalled:
            Banner(
                "Blocking needs the Hector helper",
                message: "A small service that runs as root to manage pf (the macOS firewall) and Hector's section of /etc/hosts. macOS asks for an administrator password once. It also lets Hector see system processes.",
                kind: .info,
                systemImage: "shield"
            ) {
                // The pending bar carries the prominent button when changes wait for the helper.
                if blocking.pendingChanges == 0 {
                    installButton("Install Helper…").buttonStyle(.borderedProminent)
                }
            }
        case .unreachable(let message):
            Banner("The Hector helper does not answer", message: message, kind: .danger, systemImage: "exclamationmark.shield") {
                Button("Retry") { Task { await blocking.refresh() } }
                installButton("Reinstall…")
            }
        case .ready(let status):
            if let mismatch = blocking.helperMismatch {
                Banner(
                    blocking.helperNeedsUpdate ? "Update the helper" : "This is an old copy of Hector",
                    message: Self.text(for: mismatch),
                    kind: .warning,
                    systemImage: "arrow.triangle.2.circlepath"
                ) {
                    if blocking.helperNeedsUpdate { installButton("Update Helper…") }
                }
            }
            if !status.warnings.isEmpty {
                Banner(
                    status.warnings.count == 1 ? "The helper reports a warning" : "The helper reports \(status.warnings.count) warnings",
                    message: status.warnings.joined(separator: "\n"),
                    kind: .warning
                )
            }
        }
    }

    private func installButton(_ title: String) -> some View {
        Button(title) { Task { await blocking.installHelper() } }
            .disabled(blocking.isWorking)
    }

    private static func text(for mismatch: HelperMismatch) -> String {
        switch mismatch {
        case .older(let version):
            "The helper is version \(version); this app is \(HectorVersion.current). Update it to get every feature and the latest security fixes."
        case .lacksFeatures:
            "The helper lacks features of this build of Hector (such as CPU, memory and ports of every process). Update it."
        case .newer(let version):
            "The helper is version \(version), newer than this app (\(HectorVersion.current)). Open the latest copy of Hector, or update it."
        }
    }
}

/// The rarely used actions on the helper, in the screen's header.
struct HelperMenu: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state

    var body: some View {
        if let status = blocking.helperStatus {
            Menu("Helper") {
                Section("Helper \(status.version)") {
                    Button("Remove All Rules…") { Task { await blocking.flush() } }
                        .disabled(blocking.isWorking || status.appliedAt == nil)
                        .help("Stops blocking everything and empties your blocklist.")
                    Button("Uninstall Helper…") { Task { await blocking.uninstallHelper() } }
                        .disabled(blocking.isWorking)
                        .help("Removes the helper and every rule; keeps the app and your blocklist.")
                }
                Button("Uninstall Hector…") { state.showUninstall = true }
                    .help("Removes Hector and everything it created on this Mac.")
            }
            .fixedSize()
            .help("Remove all rules, or uninstall the helper or Hector")
        }
    }
}
