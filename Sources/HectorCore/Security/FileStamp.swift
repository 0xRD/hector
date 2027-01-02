import Darwin
import Foundation

/// Tells whether the code at a path is still the one that was looked at, without reading it.
///
/// Uses the inode, the size and both dates of the file: the change date moves on every write and,
/// unlike the modification date, a program cannot set it back. For a bundle, the files its
/// signature rests on are included, because changing them leaves the bundle's folder untouched.
public struct FileStamp: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        let path: String
        let device: Int32
        let inode: UInt64
        let size: Int64
        let modified: [Int]
        let changed: [Int]

        init?(_ path: String) {
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }
            self.path = path
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            modified = [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec]
            changed = [info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec]
        }
    }

    private let entries: [Entry]

    /// `nil` when there is nothing at `path`, or nothing Hector may look at.
    public init?(path: String) {
        guard let main = Entry(path) else { return nil }
        let contents = path + "/Contents"
        let programs = ((try? FileManager.default.contentsOfDirectory(atPath: contents + "/MacOS")) ?? []).sorted().prefix(64)
        entries = [main] + ([contents + "/Info.plist", contents + "/_CodeSignature/CodeResources"]
            + programs.map { contents + "/MacOS/" + $0 }).compactMap(Entry.init)
    }
}
