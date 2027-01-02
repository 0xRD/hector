import AppKit
import HectorCore
import SwiftUI

/// The sections of the Settings screen.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, helper, notifications, apiKeys

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .helper: "Helper"
        case .notifications: "Notifications"
        case .apiKeys: "API keys"
        }
    }
}

/// The Settings screen: in the main window like every other screen, opened from the sidebar, the
/// Hector menu (⌘,) or the menu bar panel.
struct SettingsView: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(SecurityController.self) private var security
    @Environment(Notifier.self) private var notifier
    @Environment(WindowState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            ScreenHeadline(title, subtitle: subtitle) {
                if blocking.isWorking { ProgressView().controlSize(.small) }
            }
            Picker("Settings", selection: $state.settingsTab) {
                ForEach(SettingsTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.horizontal, Spacing.xl)
            .padding(.bottom, Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            tab
                // The canvas of the other screens behind the grouped form.
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ScreenFooter(command: command, facts: [FooterFact("Hector \(HectorVersion.current)")])
        }
        .fillsSplitPane()
        .canvasBackground()
    }

    @ViewBuilder
    private var tab: some View {
        switch state.settingsTab {
        case .general: GeneralSettings()
        case .helper: HelperSettings()
        case .notifications: NotificationSettings()
        case .apiKeys: VirusTotalSettings()
        }
    }

    private var title: String {
        switch state.settingsTab {
        case .general:
            return "How Hector runs on this Mac"
        case .helper:
            switch blocking.helper {
            case .checking: return "Asking the helper…"
            case .notInstalled: return "The helper is not installed"
            case .unreachable: return "The helper does not answer"
            case .ready: return blocking.helperNeedsUpdate ? "The helper needs an update" : "The helper is running"
            }
        case .notifications:
            switch AlertKind.allCases.filter({ notifier.isEnabled($0) }).count {
            case 0: return "Hector notifies you of nothing"
            case 1: return "Hector notifies you of 1 thing"
            case let count: return "Hector notifies you of \(count) things"
            }
        case .apiKeys:
            return security.hasAPIKey ? "Your key is in the Keychain" : "No API key yet"
        }
    }

    private var subtitle: String {
        switch state.settingsTab {
        case .general: "Startup, updates and the data it keeps"
        case .helper: "The small root service that blocks, and that reads what only root can see"
        case .notifications: "Made on this Mac, and sent nowhere else"
        case .apiKeys: "Optional: Hector works without one"
        }
    }

    /// The same thing in a terminal, for the sections that have it.
    private var command: String? {
        switch state.settingsTab {
        case .general: "hector version"
        case .helper: "hector helper status"
        case .notifications, .apiKeys: nil
        }
    }
}

extension View {
    /// The note under a group of settings. A grouped form aligns it to the right on its own.
    func settingsNote() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Which events Hector notifies about. All off until turned on.
private struct NotificationSettings: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        Form {
            Section {
                ForEach(AlertKind.allCases) { kind in
                    Toggle(isOn: Binding(get: { notifier.isEnabled(kind) }, set: { notifier.setEnabled(kind, $0) })) {
                        Text(kind.title)
                        Text(kind.detail)
                    }
                }
            } header: {
                Text("Notify me when")
            } footer: {
                Text("""
                Notifications are made on this Mac and go nowhere else. They need Hector running, in the window or the menu bar (see General). Clicking one opens the screen it is about.
                """)
                .settingsNote()
            }
            switch notifier.permission {
            case .denied:
                Section {
                    LabeledContent("macOS does not allow Hector's notifications") {
                        Button("Open Notifications Settings") { notifier.openNotificationSettings() }
                    }
                }
            case .unavailable:
                Section {
                    Text("Notifications need Hector.app: this copy runs outside an app bundle.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            case .notAsked, .allowed:
                EmptyView()
            }
        }
        .formStyle(.grouped)
        .task { await notifier.refreshPermission() }
    }
}

private struct VirusTotalSettings: View {
    @Environment(SecurityController.self) private var security
    @Environment(WindowState.self) private var state

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                LabeledContent("API key") {
                    if security.hasAPIKey {
                        Label("Stored in your Keychain", systemImage: "key.fill").foregroundStyle(Color.hectorOK)
                    } else {
                        Text("None").foregroundStyle(.secondary)
                    }
                }
                LabeledContent(security.hasAPIKey ? "Replace it" : "Add yours") {
                    SecureField("New API key", text: $state.apiKeyDraft, prompt: Text("Paste the key here"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 360)
                        .onSubmit(save)
                }
                HStack {
                    Button("Save", action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!APIKeyStore.isValidVirusTotalKey(state.apiKeyDraft))
                    if security.hasAPIKey {
                        Button("Remove Key", role: .destructive) { security.deleteKey() }
                    }
                    Spacer()
                    Link("Get a free key", destination: URL(string: "https://www.virustotal.com/gui/my-apikey")!)
                }
                if let message = security.keyMessage {
                    Text(message).font(.caption).foregroundStyle(Color.hectorDanger)
                }
                Toggle(isOn: Binding(get: { security.looksUpAutomatically }, set: { security.looksUpAutomatically = $0 })) {
                    Text("Look up automatically")
                    Text("After each scan, checks every non-Apple item of Persistence and Processes. Uses your free quota; cached results are not looked up again.")
                }
                .disabled(!security.hasAPIKey)
            } header: {
                Text("VirusTotal")
            } footer: {
                Text("""
                Only SHA-256 hashes are sent, when you ask or after each scan if automatic lookups are on: never the files themselves. \
                The free tier allows 4 lookups per minute and 500 per day; results are cached for 7 days. \
                The key stays in your login Keychain.
                """)
                .settingsNote()
            }
        }
        .formStyle(.grouped)
        .onAppear { security.refreshKeyState() }
        // A key typed but not saved does not stay in memory.
        .onDisappear { state.apiKeyDraft = "" }
    }

    private func save() {
        if security.saveKey(state.apiKeyDraft) {
            // Never keep the key in memory longer than needed.
            state.apiKeyDraft = ""
        }
    }
}

/// Hector's data on this Mac, and the way out.
private struct GeneralSettings: View {
    @Environment(WindowState.self) private var state
    @Environment(AppPreferences.self) private var preferences
    @Environment(UpdateChecker.self) private var updates
    @Environment(ConnectionMonitor.self) private var monitor

    var body: some View {
        VStack(spacing: 0) {
            databaseNotice
                .padding(.horizontal, Spacing.xl)
                .padding(.top, Spacing.xs)
            form
        }
        .onAppear { monitor.checkDatabaseDates() }
    }

    /// Like the helper's: shown only when there is something to do.
    @ViewBuilder
    private var databaseNotice: some View {
        if monitor.databaseUpdate == .updating {
            let progress = monitor.databaseProgress
            Banner(progress < 1 ? "Downloading the databases…" : "Checking the databases…",
                   kind: .info, systemImage: "arrow.down.circle") {
                HStack(spacing: Spacing.sm) {
                    ProgressView(value: progress).frame(width: 160)
                    Text("\(Int(progress * 100))%").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        } else if case .failed(let message) = monitor.databaseUpdate {
            Banner("The databases were not updated", message: "\(message)\nWhat could not be replaced stays in use.", kind: .warning) {
                Button("Try Again") { Task { await monitor.updateDatabases() } }
            }
        } else if monitor.databasesAreOld {
            Banner("Update the databases",
                   message: "The countries or network names on this Mac are over a month old. DB-IP publishes new ones every month.",
                   kind: .warning, systemImage: "arrow.triangle.2.circlepath") {
                updateButton
            }
        }
    }

    private var updateButton: some View {
        Button("Update Now") { Task { await monitor.updateDatabases() } }
            .disabled(monitor.databaseDates.isEmpty)
    }

    private var form: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })) {
                    Text("Open Hector at login")
                    Text("Starts Hector when you log in, so the camera and microphone log covers the whole session.")
                }
                Toggle(isOn: Binding(get: { preferences.keepsRunningInMenuBar }, set: { preferences.keepsRunningInMenuBar = $0 })) {
                    Text("Keep running in the menu bar")
                    Text("Closing the window leaves Hector in the menu bar instead of quitting. At login it opens there, without a window.")
                }
                if loginItem.needsApproval {
                    LabeledContent("Switched off in System Settings") {
                        Button("Open Login Items") { loginItem.openSystemSettings() }
                    }
                }
                if let error = loginItem.error {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Startup")
            } footer: {
                Text("Blocking does not depend on this: the helper enforces your rules from boot, even when Hector is closed.")
                    .settingsNote()
            }
            Section {
                Toggle(isOn: Binding(get: { updates.isEnabled }, set: { updates.isEnabled = $0 })) {
                    Text("Check for new versions weekly")
                    Text("Asks GitHub for the number of Hector's latest release. Nothing is downloaded or installed by itself.")
                }
                LabeledContent {
                    HStack(spacing: Spacing.sm) {
                        if updates.status == .checking { ProgressView().controlSize(.small) }
                        Button("Check Now") { Task { await updates.checkNow() } }
                            .disabled(updates.status == .checking)
                    }
                } label: {
                    Text("Version \(HectorVersion.current)")
                    Text(updateStatus)
                }
                if let release = updates.availableRelease {
                    HStack {
                        Spacer()
                        Button(UpdateChecker.installedWithHomebrew ? "How to Update…" : "Open Release Page…") {
                            UpdateChecker.presentAvailable(release)
                        }
                    }
                }
            } header: {
                Text("Updates")
            } footer: {
                Text(UpdateChecker.installedWithHomebrew
                     ? "Installed with Homebrew: \u{201C}brew upgrade hector\u{201D} updates Hector. The helper and your rules stay in place."
                     : "Installed from a zip: download the new one from its release page. The helper and your rules stay in place.")
                    .settingsNote()
            }
            Section {
                ForEach(ConnectionMonitor.Database.allCases, id: \.self) { database in
                    LabeledContent(database.title) {
                        Text(monitor.databaseDates[database].map { Display.dateTime($0) } ?? "Not downloaded")
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    // The notice above has the button when they are old.
                    if !monitor.databasesAreOld && monitor.databaseUpdate == .idle { updateButton }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([LegacyMigration.userDataDirectory])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: LegacyMigration.userDataDirectory.path))
                }
            } header: {
                Text("Data on this Mac")
            } footer: {
                Text("DB-IP Lite databases (CC BY 4.0), published monthly. Hector says when yours are over 30 days old, and downloads them only when you ask. Every lookup stays on this Mac.")
                    .settingsNote()
            }
            Section {
                LabeledContent {
                    Button("Uninstall Hector…", role: .destructive) { state.showUninstall = true }
                } label: {
                    Text("Uninstall")
                    Text("Removes the helper, every rule, the databases, the API key and the app.")
                }
            }
            Section { AboutHector() }
        }
        .formStyle(.grouped)
        .onAppear { loginItem.refresh() }
    }

    private var loginItem: LoginItem { .shared }

    private var updateStatus: String {
        switch updates.status {
        case .checking: return "Checking…"
        case .available(let release): return "Hector \(release.version) is available."
        case .failed(let message): return message
        case .upToDate, .idle:
            guard let last = updates.lastCheck else { return updates.isEnabled ? "Not checked yet." : "Not checked automatically." }
            return "Up to date · checked \(Display.relative(last))."
        }
    }

}

/// Who Hector is, in a few lines: the wordmark, what it does and the version.
private struct AboutHector: View {
    var body: some View {
        VStack(spacing: Spacing.lg) {
            HectorWordmark(size: 30)
            VStack(spacing: Spacing.xs) {
                Text("Hector holds the gate for your Mac.")
                    .font(.sectionTitle)
                Text("It watches what connects, what starts by itself and what runs, and tells you plainly when something is worth a look.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 400)
            VStack(spacing: Spacing.xxs) {
                Text("Version \(HectorVersion.current) · open source")
                    .monospacedDigit()
                Text("Netbite, its network module, was the name of the app up to 0.3.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}
