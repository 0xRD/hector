import HectorCore
import SwiftUI

/// The helper itself: is it there, which version, and how to install, update or remove it. What it
/// blocks is on the Blocklists screen.
struct HelperSettings: View {
    @Environment(BlockingController.self) private var blocking

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: Spacing.sm) {
                HelperNotice()
                // While changes wait, the footer's bar says what went wrong with them.
                if blocking.pendingChanges == 0, let error = blocking.lastError {
                    Banner("Hector could not finish that", message: error, kind: .danger)
                }
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.top, Spacing.xs)
            Form {
                status
                if blocking.helper != .notInstalled { removal }
            }
            .formStyle(.grouped)
        }
        .task { await blocking.refresh() }
    }

    private var status: some View {
        Section {
            LabeledContent("Helper") {
                Text(version).foregroundStyle(.secondary).monospacedDigit()
            }
            LabeledContent("This app") {
                Text("Version \(HectorVersion.current)").foregroundStyle(.secondary).monospacedDigit()
            }
            if let status = blocking.helperStatus {
                LabeledContent("Firewall (pf)") {
                    Text(!status.pfEnabled ? "Off" : status.anchorLoaded ? "On, with Hector's rules" : "On, without Hector's rules")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Rules last applied") {
                    Text(status.appliedAt.map { Display.dateTime($0) } ?? "Never").foregroundStyle(.secondary)
                }
                // An older helper does not say: nothing, rather than "none".
                if status.countriesDownloadedAt != nil || blocking.helperInfo?.supports(.countriesDate) == true {
                    LabeledContent("Country database") {
                        Text(status.countriesDownloadedAt.map { Display.dateTime($0) } ?? "Not downloaded").foregroundStyle(.secondary)
                    }
                    .help("The helper's own copy, used to block countries. Renewed every 30 days while a country is blocked. The map uses the app's copy, in General.")
                }
            }
            LabeledContent("Log") {
                Text(HelperPaths.logFile).font(.dataMonoCaption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } header: {
            Text("Status")
        } footer: {
            Text("Updating Hector does not replace the helper: Hector says so here and in the sidebar when it is time to.")
                .settingsNote()
        }
    }

    private var version: String {
        switch blocking.helper {
        case .checking: "Asking…"
        case .notInstalled: "Not installed"
        case .unreachable: "No answer"
        case .ready(let status): "Version \(status.version)"
        }
    }

    private var removal: some View {
        Section {
            LabeledContent {
                Button("Remove All Rules…") { Task { await blocking.flush() } }
                    .disabled(blocking.isWorking || blocking.helperStatus?.appliedAt == nil)
            } label: {
                Text("Stop blocking everything")
                Text("Empties your blocklist and keeps the helper.")
            }
            LabeledContent {
                Button("Uninstall Helper…", role: .destructive) { Task { await blocking.uninstallHelper() } }
                    .disabled(blocking.isWorking)
            } label: {
                Text("Uninstall the helper")
                Text("Removes the helper and every rule it enforces. Keeps the app and your blocklist.")
            }
        } header: {
            Text("Remove")
        } footer: {
            Text("macOS asks for an administrator password. To remove Hector as a whole, see General.")
                .settingsNote()
        }
    }
}

/// On the Blocklists screen, when blocking cannot work as it should: what is wrong, and the way to
/// where it is fixed.
struct HelperNeededBanner: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state

    var body: some View {
        if let (title, message, kind) = text {
            Banner(title, message: message, kind: kind, systemImage: "shield") {
                Button("Open Helper Settings") { state.openSettings(.helper) }
            }
        }
    }

    private var text: (String, String, StatusKind)? {
        switch blocking.helper {
        case .checking:
            return nil
        case .notInstalled:
            return ("Blocking needs the Hector helper", "A small service that runs as root. macOS asks for an administrator password once.", .info)
        case .unreachable:
            return ("The Hector helper does not answer", "What it already blocks may still be active. Changes you make here are kept, and can be applied once it answers.", .danger)
        case .ready(let status):
            if blocking.helperMismatch != nil {
                return ("The helper and the app are different versions", "Some of what is on this screen may not work until they match.", .warning)
            }
            guard !status.warnings.isEmpty else { return nil }
            return ("The helper reports a problem", status.warnings.joined(separator: "\n"), .warning)
        }
    }
}

/// Shown above the status only when the helper needs something: missing, silent, out of date, or
/// reporting a warning.
private struct HelperNotice: View {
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
                } else {
                    installButton("Install Helper…")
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
