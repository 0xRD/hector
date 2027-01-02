import Foundation
import Testing
@testable import HectorCore

@Suite struct KnownProgramsTests {
    private func agent(_ program: String?, _ arguments: [String] = [], category: PersistenceItem.Category = .launchAgent,
                       details: [String: String] = [:]) -> PersistenceItem {
        PersistenceItem(category: category, scope: .user, label: "com.example.agent", configurationPath: "/x.plist",
                        executablePath: program, arguments: arguments, details: details)
    }

    private func signature(_ level: TrustLevel, team: String? = nil) -> CodeSignatureInfo {
        CodeSignatureInfo(path: "/x", trustLevel: level, isSigned: true, isValid: true, isAdHoc: false, isApplePlatform: false,
                          isAppStore: false, isDeveloperID: false, isNotarized: false, hasHardenedRuntime: false, teamIdentifier: team)
    }

    @Test func reportsAnotherProgramArgumentsOrSigner() throws {
        var known = KnownPrograms()
        func admit(_ item: PersistenceItem, _ signature: CodeSignatureInfo?) throws -> [String] {
            known.admit(["a": try #require(ProgramFingerprint(item, signature: signature))])["a"] ?? []
        }
        let team = signature(.developerIDNotarized, team: "AAA")
        #expect(try admit(agent("/a", ["/a", "-x"]), team).isEmpty)
        #expect(try admit(agent("/a", ["/a", "-x"]), team).isEmpty)
        #expect(try admit(agent("/b", ["/a", "-x"]), team) == ["runs /b instead of /a"])
        #expect(try admit(agent("/b", ["/a", "-y"]), team) == ["is started with other arguments or settings"])
        #expect(try admit(agent("/b", ["/a", "-y"], details: ["injects": "DYLD_INSERT_LIBRARIES=/l"]), team).count == 1)
        #expect(try admit(agent("/b", ["/a", "-y"]), team).count == 1)
        // The ticket was not known: the same developer all the same.
        #expect(try admit(agent("/b", ["/a", "-y"]), signature(.developerID, team: "AAA")).isEmpty)
        // A signature that could not be read says nothing, and the last one known is kept.
        #expect(try admit(agent("/b", ["/a", "-y"]), nil).isEmpty)
        #expect(try admit(agent("/b", ["/a", "-y"]), signature(.adHoc)) == ["is signed by nobody (ad hoc) instead of team AAA"])
    }

    @Test func aRemovedItemCannotComeBackChangedUnnoticed() throws {
        var known = KnownPrograms()
        _ = known.admit(["a": try #require(ProgramFingerprint(agent("/a"), signature: nil))])
        #expect(known.admit([:]).isEmpty)
        #expect(known.admit(["a": try #require(ProgramFingerprint(agent("/b"), signature: nil))])["a"] != nil)
    }

    @Test func itemsSharingAnIdentityAreNotCompared() throws {
        var known = KnownPrograms()
        let a = try #require(ProgramFingerprint(agent("/a"), signature: nil))
        let b = try #require(ProgramFingerprint(agent("/b"), signature: nil))
        #expect(known.admit(["i": a, "i#2": b]).isEmpty)
        #expect(known.admit(["i": b, "i#2": a]).isEmpty)
    }

    @Test func followsOnlyWhatHasAProgramAndKeepsNoArguments() throws {
        #expect(ProgramFingerprint(agent(nil), signature: nil) == nil)
        #expect(ProgramFingerprint(agent("/a", category: .browserExtension), signature: nil) == nil)
        var known = KnownPrograms()
        _ = known.admit(["a": try #require(ProgramFingerprint(agent("/a", ["--token=secret"]), signature: nil))])
        let url = FileManager.default.temporaryDirectory.appending(path: "hector-known-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        known.save(to: url)
        #expect(KnownPrograms.load(from: url) == known)
        #expect(!(try String(contentsOf: url, encoding: .utf8)).contains("secret"))
    }
}

@Suite struct FileStampTests {
    @Test func seesAReplacedProgramEvenWithItsDatePutBack() throws {
        let files = FileManager.default
        let app = files.temporaryDirectory.appending(path: "hector-stamp-\(UUID().uuidString).app")
        let program = app.appending(path: "Contents/MacOS/tool")
        try files.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: app) }
        try Data("one".utf8).write(to: program)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try files.setAttributes([.modificationDate: date], ofItemAtPath: program.path)
        let file = try #require(FileStamp(path: program.path))
        let bundle = try #require(FileStamp(path: app.path))
        #expect(FileStamp(path: program.path) == file)
        #expect(FileStamp(path: app.path) == bundle)

        // Same size, written in place, old date restored.
        let handle = try FileHandle(forWritingTo: program)
        try handle.write(contentsOf: Data("two".utf8))
        try handle.close()
        try files.setAttributes([.modificationDate: date], ofItemAtPath: program.path)
        #expect(FileStamp(path: program.path) != file)
        #expect(FileStamp(path: app.path) != bundle)
        #expect(FileStamp(path: app.path + "/none") == nil)
    }
}

@Suite struct AppleClaimTests {
    private func item(_ category: PersistenceItem.Category, program: String? = nil, declaredIn: String? = nil) -> PersistenceItem {
        PersistenceItem(category: category, scope: .apple, label: "com.apple.example", configurationPath: declaredIn, executablePath: program)
    }

    @Test func believesOnlyProtectedFoldersAndApplesSignature() {
        let program = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let borrowed = AppleClaim.checked(item(.loginItem, program: program)) { _ in false }
        #expect(borrowed.scope == .user)
        #expect(borrowed.notes == ["uses an Apple identifier but is not signed by Apple"])
        #expect(AppleClaim.checked(item(.loginItem, program: program)) { _ in true }.scope == .apple)
        #expect(AppleClaim.checked(item(.loginItem, program: "/System/Library/CoreServices/Finder.app")) { _ in false }.scope == .apple)
        // Nothing there: nothing can run.
        #expect(AppleClaim.checked(item(.loginItem, program: "/nowhere/x.app")) { _ in false }.scope == .apple)
        // A helper inside an app is given relative to it.
        #expect(AppleClaim.checked(item(.loginItem, program: "Contents/Library/LoginItems/x.app")) { _ in true }.scope == .user)
    }

    @Test func aJobIsJudgedByItsDeclaration() throws {
        let plist = FileManager.default.temporaryDirectory.appending(path: "com.apple.\(UUID().uuidString).plist")
        try Data().write(to: plist)
        defer { try? FileManager.default.removeItem(at: plist) }
        let job = AppleClaim.checked(item(.backgroundTask, program: "/bin/sh", declaredIn: plist.path)) { _ in true }
        #expect(job.scope == .user)
        #expect(job.notes == ["uses an Apple identifier but is not part of macOS"])
    }

    /// As macOS lists Weather's menu: relative to the app, found through the parent record.
    @Test func findsAHelperInsideItsApp() {
        func dump(_ apps: [String]) -> [PersistenceItem] {
            let parents = apps.enumerated().map { index, url in
                " #\(index + 1):\n Name: Weather\n Type: app (0x2)\n Identifier: 2.com.apple.weather\n URL: \(url)\n"
            }
            return PersistenceParsers.backgroundTaskItems("Records for UID 501 : X\n" + parents.joined() + """
             #9:
             Name: WeatherMenu
             Type: login item (0x4)
             Identifier: 4.com.apple.weather.menu
             URL: Contents/Library/LoginItems/WeatherMenu.app
             Parent Identifier: 2.com.apple.weather
            """).filter { $0.label == "WeatherMenu" }
        }
        let real = "file:///System/Applications/Weather.app/"
        let inside = "Contents/Library/LoginItems/WeatherMenu.app"
        #expect(dump([real]).map(\.executablePath) == ["/System/Applications/Weather.app/" + inside])
        #expect(dump(["/System/Applications/Weather.app"]).map(\.executablePath) == ["/System/Applications/Weather.app/" + inside])
        // Another app borrowing the parent's identifier makes it uncertain.
        #expect(dump([real, "file:///Users/Shared/Fake.app/"]).map(\.executablePath) == [inside])
        #expect(dump([]).map { AppleClaim.checked($0).scope } == [.user])
    }

    @Test func protectedFolders() {
        #expect(AppleClaim.isProtected("/bin/sh"))
        #expect(!AppleClaim.isProtected("/System/Volumes/Data/Users/x/y.app"))
        #expect(!AppleClaim.isProtected("/System/../Users/Shared"))
        #expect(!AppleClaim.isProtected("/usr/local/bin/x"))
        #expect(!AppleClaim.isProtected("/Applications/x.app"))
    }

    @Test func readsApplesSignature() throws {
        #expect(CodeSignature.isSignedByApple("/bin/ls"))
        let script = FileManager.default.temporaryDirectory.appending(path: "hector-unsigned-\(UUID().uuidString)")
        try Data("#!/bin/sh\n".utf8).write(to: script)
        defer { try? FileManager.default.removeItem(at: script) }
        #expect(!CodeSignature.isSignedByApple(script.path))
    }

    @Test func aSystemExtensionWithATeamIsNotApples() {
        let items = PersistenceParsers.systemExtensions("""
        --- com.apple.system_extension.network_extension
        *\t*\tTEAM123456\tcom.apple.fake (1/1)\tFake\t[activated enabled]
        *\t*\t-\tcom.apple.real (1/1)\tReal\t[activated enabled]
        """)
        #expect(items.map(\.scope) == [.system, .apple])
    }
}

@Suite struct CountryRefreshTests {
    @Test func theStatusCarriesTheDateAndAHelperWithoutItIsOutdated() throws {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        func status(_ date: Date?) -> HelperStatus {
            HelperStatus(version: HectorVersion.current, pfEnabled: true, anchorLoaded: true, appliedAt: nil, blocklist: nil,
                         blockTableCount: 0, geoTableCount: 0, hostsDomainCount: 0, warnings: [], countriesDownloadedAt: date)
        }
        // Without the date the field is absent, which is also what an older helper sends.
        for sent in [status(date), status(nil)] {
            #expect(try JSONDecoder.hector.decode(HelperStatus.self, from: JSONEncoder.hectorWire.encode(sent)) == sent)
        }
        var helper = HelperInfo.current
        #expect(!helper.isOutdated)
        helper.capabilities.removeAll { $0 == HelperCapability.countriesDate.rawValue }
        #expect(helper.isOutdated)
    }

    @Test func replacesAnOldDatabaseWithoutInsisting() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func due(days: Double?, attemptedHoursAgo hours: Double? = nil) -> Bool {
            GeoIPUpdater.isDue(downloadedAt: days.map { now - $0 * 86_400 }, attemptedAt: hours.map { now - $0 * 3_600 }, now: now)
        }
        #expect(due(days: nil))
        #expect(!due(days: 29))
        #expect(due(days: 31))
        #expect(!due(days: 31, attemptedHoursAgo: 5))
        #expect(due(days: 31, attemptedHoursAgo: 7))
    }

    @Test func refusesADatabaseTooSmallToBeReal() throws {
        let database = try GeoIPDatabase(csv: Data("192.0.2.0,192.0.2.255,FR\n".utf8))
        #expect(throws: GeoIPUpdater.UpdateError.self) { try GeoIPUpdater.checkPlausible(database) }
    }
}
