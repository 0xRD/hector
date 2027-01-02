import Darwin
import Foundation

/// Checks items that count as Apple's because of their identifier.
///
/// Apple's items are hidden by default and never announced, but anyone can call an app
/// `com.apple.something`. Such a name is believed only for what macOS protects or Apple signed.
enum AppleClaim {
    /// `item` as it is when it is not Apple's or the claim holds; otherwise moved to the user's or
    /// the system's items, with a note.
    static func checked(_ item: PersistenceItem,
                        isSignedByApple: (String) -> Bool = CodeSignature.isSignedByApple) -> PersistenceItem {
        guard item.scope == .apple else { return item }
        // A job is what its declaration says: Apple's own shell, started by someone else's file,
        // is not Apple's item. An app is the code itself.
        let isJob = item.category == .backgroundTask
        let path = isJob ? item.configurationPath : item.executablePath
        let note: String
        if let path, path.hasPrefix("/") {
            if isProtected(path) || isMissing(path) { return item }
            // A job may also be declared inside one of Apple's own apps, Xcode for instance.
            let code = isJob ? SocketCollector.appBundle(containing: path).path : path
            if let code, isSignedByApple(code) { return item }
            note = isJob ? "uses an Apple identifier but is not part of macOS" : "uses an Apple identifier but is not signed by Apple"
        } else {
            note = "uses an Apple identifier, which could not be checked"
        }
        var item = item
        item.scope = item.details["uid"] == "0" || item.details["type"] == "daemon" ? .system : .user
        item.notes.append(note)
        return item
    }

    /// In a folder only macOS can write, once links and `..` are resolved.
    static func isProtected(_ path: String) -> Bool {
        let real = HelperSandboxProfile.realPath(path)
        // The data volume, which anyone may write to, is mounted inside /System.
        guard !real.hasPrefix("/System/Volumes/"), !real.split(separator: "/").contains("..") else { return false }
        return ["/System/", "/Library/Apple/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/usr/lib/", "/bin/", "/sbin/"]
            .contains(where: real.hasPrefix)
    }

    /// Nothing there, so nothing that could run. A file Hector may not look at is not missing.
    private static func isMissing(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }
}
