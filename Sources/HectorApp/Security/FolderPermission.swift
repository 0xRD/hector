import AppKit
import HectorCore

/// Asks for one closed folder with an open panel already placed on it. macOS has no way for an app
/// to request a folder, but takes a folder chosen in this panel as allowed, and that folder only.
/// Checked on macOS 27.3.1: the access outlives a relaunch and a build with another signature.
@MainActor
enum FolderPermission {
    /// - Returns: whether the user chose the folder; `false` when they cancelled.
    static func ask(for folder: RefusedFolder, step: Int, of count: Int) -> Bool {
        let url = URL(fileURLWithPath: folder.path, isDirectory: true)
        let guardian = SameFolderOnly(url)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = url
        panel.delegate = guardian
        panel.prompt = "Allow"
        let progress = count > 1 ? " (\(step) of \(count))" : ""
        panel.message = "\(folder.owner)\(progress): click Allow, without choosing another folder, to let Hector read this one."
        // The panel holds its delegate weakly.
        return withExtendedLifetime(guardian) { panel.runModal() == .OK }
    }
}

/// Turns down any other folder, so that a stray click does not open more than what is needed.
private final class SameFolderOnly: NSObject, NSOpenSavePanelDelegate {
    private let folder: URL

    init(_ folder: URL) { self.folder = folder }

    func panel(_ sender: Any, validate url: URL) throws {
        guard url.resolvingSymlinksInPath().path != folder.resolvingSymlinksInPath().path else { return }
        (sender as? NSOpenPanel)?.directoryURL = folder
        throw CocoaError(.userCancelled, userInfo: [
            NSLocalizedDescriptionKey: "That is another folder.",
            NSLocalizedRecoverySuggestionErrorKey: "Hector only needs “\(folder.lastPathComponent)”. The panel is back on it: click Allow again.",
        ])
    }
}
