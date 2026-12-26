import Foundation
import Testing
@testable import HectorCore

@Suite struct KnownSetTests {
    @Test func firstAdmissionAnnouncesNothing() {
        var set = KnownSet()
        #expect(set.admit(["a", "b"], group: "agents").isEmpty)
        #expect(set.admit(["a", "b", "c"], group: "agents") == ["c"])
        #expect(set.admit(["a", "c"], group: "agents").isEmpty)
        // A removed key that comes back is not new.
        #expect(set.admit(["b"], group: "agents").isEmpty)
    }

    @Test func groupsAreBaselinedSeparately() {
        var set = KnownSet()
        _ = set.admit(["a"], group: "files")
        // Login items read for the first time (the helper was just installed): nothing announced.
        #expect(set.admit(["x", "y"], group: "login").isEmpty)
        #expect(set.admit(["x", "y", "z"], group: "login") == ["z"])
        #expect(set.isKnown("a", group: "files"))
        #expect(!set.isKnown("a", group: "login"))
        set.reset(group: "login")
        #expect(set.admit(["w"], group: "login").isEmpty)
    }

    @Test func anEmptyFirstAdmissionStillBaselines() {
        var set = KnownSet()
        #expect(set.admit([], group: "taps").isEmpty)
        #expect(set.admit(["t"], group: "taps") == ["t"])
    }

    /// A scan that read these extensions ("Browser/name") and found these browsers closed.
    private func scan(_ extensions: [String], closed: [String] = [], failed: [String] = []) -> PersistenceReport {
        let items = extensions.map { name in
            PersistenceItem(category: .browserExtension, scope: .user, label: name,
                            details: ["browser": String(name.prefix { $0 != "/" })], id: name)
        }
        return PersistenceReport(
            scannedAt: Date(), duration: 0, ranAsRoot: false, items: items,
            sources: [PersistenceSourceStatus(name: "Chromium browsers", itemCount: items.count,
                                              refused: closed.map { RefusedFolder(owner: $0, path: "/\($0)") })]
                + failed.map { PersistenceSourceStatus(name: $0, itemCount: 0, notes: ["could not list"]) })
    }

    private func admit(_ report: PersistenceReport, into set: inout KnownSet) -> [String] {
        set.admitBrowserExtensions(report.items, report: report)
    }

    @Test func openingOneBrowserStillAnnouncesTheOthers() {
        var set = KnownSet()
        #expect(admit(scan(["Firefox/a"], closed: ["Google Chrome", "Brave"]), into: &set).isEmpty)
        // Chrome is allowed at the moment a Firefox extension appears: only the latter is new.
        #expect(admit(scan(["Firefox/a", "Firefox/b", "Google Chrome/x"], closed: ["Brave"]), into: &set) == ["Firefox/b"])
        #expect(admit(scan(["Firefox/a", "Google Chrome/x", "Google Chrome/y"], closed: ["Brave"]), into: &set) == ["Google Chrome/y"])
        // Closed again, then open: what was known stays known, what appeared meanwhile is new.
        #expect(admit(scan(["Firefox/a"], closed: ["Google Chrome", "Brave"]), into: &set).isEmpty)
        #expect(admit(scan(["Google Chrome/x", "Google Chrome/y", "Google Chrome/z"]), into: &set) == ["Google Chrome/z"])
    }

    @Test func aBrowserWithoutExtensionsAnnouncesItsFirstOne() {
        var set = KnownSet()
        #expect(admit(scan([], failed: ["Safari"]), into: &set).isEmpty)
        #expect(admit(scan(["Vivaldi/a", "Safari/s"]), into: &set) == ["Vivaldi/a"])
        #expect(admit(scan(["Safari/s", "Safari/t"]), into: &set) == ["Safari/t"])
    }

    @Test func updatingKeepsWhatTheSharedGroupKnew() {
        // As left by 0.6.0 (one group), then 0.6.1 (one group per set of closed browsers).
        for old in ["browserExtension", "browserExtension-without:Brave,Google Chrome"] {
            var set = KnownSet()
            _ = set.admit(["Firefox/a", "Google Chrome/x"], group: old)
            // The first scan after the update: a Firefox extension installed just before is new;
            // Edge was never read, so nothing is said about it.
            #expect(admit(scan(["Firefox/a", "Firefox/b", "Microsoft Edge/e"], closed: ["Google Chrome"]), into: &set) == ["Firefox/b"])
            #expect(set.groups.contains(old))
            // Chrome's turn, with what it had before.
            #expect(admit(scan(["Google Chrome/x", "Google Chrome/y"]), into: &set) == ["Google Chrome/y"])
            #expect(!set.groups.contains(old))
        }
    }

    @Test func savesAndLoads() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "hector-known-\(UUID().uuidString)/known.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = KnownSetFile(url: url)
        #expect(file.load() == KnownSet())
        var set = KnownSet()
        _ = set.admit(["a"], group: "g")
        file.save(set)
        var loaded = file.load()
        #expect(loaded == set)
        #expect(loaded.admit(["a", "b"], group: "g") == ["b"])
        try Data("garbage".utf8).write(to: url)
        #expect(file.load() == KnownSet())
    }

    @Test func folderWatcherReportsANewFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hector-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (stream, continuation) = AsyncStream.makeStream(of: [String].self)
        let watcher = FolderWatcher(paths: [folder.resolvingSymlinksInPath().path], latency: 0.1) { continuation.yield($0) }
        watcher.start()
        defer { watcher.stop() }
        try await Task.sleep(for: .milliseconds(300))
        try Data("x".utf8).write(to: folder.appending(path: "com.example.agent.plist"))
        let first = await withTaskGroup(of: [String]?.self) { group in
            group.addTask { await stream.first { _ in true } }
            group.addTask { try? await Task.sleep(for: .seconds(10)); return nil }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
        #expect(first?.isEmpty == false)
    }
}
