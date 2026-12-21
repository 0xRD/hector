import Foundation
import Testing
@testable import HectorCore

@Suite struct BlocklistChangesTests {
    private let ads = Rule(target: RuleTarget("ads.example.net")!)
    private let range = Rule(target: RuleTarget("203.0.113.0/24")!)
    private let off = Rule(target: RuleTarget("198.51.100.7")!, isEnabled: false)

    @Test func identicalBlocklistsHaveNoChange() {
        let blocklist = Blocklist(rules: [ads, off], blockedCountries: ["KP"], hostsLists: ["easyprivacy"], allowedDomains: ["example.com"])
        #expect(blocklist.changes(from: blocklist).isEmpty)
        #expect(Blocklist().changes(from: Blocklist()).isEmpty)
    }

    @Test func everyKindOfChangeIsReportedOnce() {
        let applied = Blocklist(rules: [ads, range], blockedCountries: ["KP"], hostsLists: ["easyprivacy"], allowedDomains: ["a.example"])
        var switchedOff = ads
        switchedOff.isEnabled = false
        let added = Rule(target: RuleTarget("new.example.org")!)
        let draft = Blocklist(rules: [added, switchedOff, off], blockedCountries: ["RU"], hostsLists: ["hagezi-light"],
                              allowedDomains: ["b.example"])
        #expect(draft.changes(from: applied) == [
            .block(.rule(added.target)),
            .unblock(.rule(ads.target)),
            .editSwitchedOffRule(off.target),
            .unblock(.rule(range.target)),
            .unblock(.list("easyprivacy")),
            .block(.list("hagezi-light")),
            .unblock(.country("KP")),
            .block(.country("RU")),
            .disallow("a.example"),
            .allow("b.example"),
        ])
    }

    @Test func deletingASwitchedOffRuleUnblocksNothing() {
        #expect(Blocklist().changes(from: Blocklist(rules: [off])) == [.editSwitchedOffRule(off.target)])
    }

    @Test func entriesMergeTheDraftAndWhatIsApplied() {
        var switchedOff = range
        switchedOff.isEnabled = false
        let added = Rule(target: RuleTarget("new.example.org")!)
        let applied = Blocklist(rules: [ads, range, off], blockedCountries: ["KP"], hostsLists: ["easyprivacy", "from-the-future"])
        let draft = Blocklist(rules: [added, switchedOff, off], blockedCountries: ["KP", "BY"],
                              hostsLists: ["stevenblack-unified", "easyprivacy", "from-the-future"])
        let entries = draft.blockedEntries(applied: applied)
        #expect(entries.map(\.content) == [
            .list("stevenblack-unified"), .list("easyprivacy"), .list("from-the-future"),
            .country("BY"), .country("KP"),
            .rule(added), .rule(switchedOff), .rule(ads),
        ])
        #expect(entries.map(\.isApplied) == [false, true, true, false, true, false, true, true])
        #expect(entries.map(\.isInDraft) == [true, true, true, true, true, true, false, false])
        #expect(entries.filter(\.isPending).count == 5)
        #expect(Set(entries.map(\.id)).count == entries.count)
    }

    @Test func rulesSwitchedOffOnBothSidesAreNotBlocked() {
        let blocklist = Blocklist(rules: [off])
        #expect(blocklist.blockedEntries(applied: blocklist).isEmpty)
    }
}
