import Foundation

/// A folder that exists but that macOS did not let Hector open. Since macOS 27, other apps' data
/// folders are protected, Chrome's among them: an unread folder must not pass for an empty one.
public struct RefusedFolder: Codable, Hashable, Sendable {
    /// Whose folder it is, e.g. "Google Chrome".
    public var owner: String
    public var path: String

    public init(owner: String, path: String) {
        self.owner = owner
        self.path = path
    }

    /// Whether the folder still may not be read.
    public var isClosed: Bool {
        do {
            _ = try Self.names(at: URL(fileURLWithPath: path))
            return false
        } catch {
            return true
        }
    }

    /// The names in a folder; `nil` when there is no such folder.
    /// - Throws: the error when the folder is there but may not be read.
    static func names(at url: URL) throws -> [String]? {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: url.path)
        } catch CocoaError.fileReadNoPermission {
            throw CocoaError(.fileReadNoPermission)
        } catch {
            return nil
        }
    }
}

/// How this version of macOS lets an app into one protected folder.
public enum FolderAccess: Hashable, Sendable {
    /// macOS 27.3 and later: one folder at a time, in Files & Folders.
    case singleFolder
    /// Before: nothing between "no" and Full Disk Access.
    case fullDiskOnly

    public static func on(_ version: OperatingSystemVersion) -> FolderAccess {
        (version.majorVersion, version.minorVersion) >= (27, 3) ? .singleFolder : .fullDiskOnly
    }

    public static var current: FolderAccess { on(ProcessInfo.processInfo.operatingSystemVersion) }

    /// The Files & Folders pane, where a single folder can be allowed; `nil` when there is no such choice.
    public var settingsURL: URL? {
        switch self {
        case .singleFolder:
            URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")
        case .fullDiskOnly: nil
        }
    }

    /// What the user can do, never more access than the folder itself needs.
    /// - Parameter app: who to allow: Hector, or the terminal for the command-line tool.
    public func advice(for app: String) -> String {
        switch self {
        case .singleFolder:
            "To include them, add \(app) and only the folders named here in System Settings → Privacy & Security → Files & Folders. Full Disk Access is not needed."
        case .fullDiskOnly:
            "This version of macOS has no switch for a single folder. Full Disk Access would open them, with Mail, Messages and everything else, so Hector does not ask for it."
        }
    }
}
