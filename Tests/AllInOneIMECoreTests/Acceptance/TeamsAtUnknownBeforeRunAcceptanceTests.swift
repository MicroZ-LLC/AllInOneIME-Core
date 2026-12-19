import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 3, finding B1 (BLOCKER, maintainer decision d), the independent review of eff34839: where the record does not know
// what was before a run of text the input method put in (no off-path read could be made), and a ⌫ reached into that
// text, the FIELD decides, unless `SessionServices.staleAfterBackspace` is true for the app (a new shell seam, coordinator
// decision 0: the Mac answers yes for a web view host, Microsoft Teams, no for every other app; default `{ _ in false }`);
// then the record wins: nothing known, the list opens. Runs only of characters typed straight in keep release-0.7.9's
// behaviour (Core #19), whatever the flag.
//
// Hosts where no off-path read is made (`readBeforeRun` needs the field known to be no password field, `fieldToldNone`):
//   - Chrome-like: truthful, its password-field check unknown (`cannotTellPasswordField`, tree asleep).
//   - Slack-like: the same with `services.wakesTree` true (an Electron app whose tree the shell wakes), flag false.
//   - Held: the answer of the check is held back (`fieldReadsWait`), never arrives before the keys.
// Spec: with "谢" already there, "xiexie ␣ ⌫ ⌫ @" is "谢@", no list (passes on release-0.7.9: no record at all).
// The Teams model with the check unknown (real Teams: tree asleep, no read) and the flag true: the record wins:
//   "nihao ␣ ⌫ ⌫ @" in the emptied box opens the list; "nihao ␣ ⌫ @" is the key's own character after 你;
//   "nihao ␣ ⌫ ⌫ ⌫ @" opens the list (decision b without a read).
// Known limit, written down, NOT asserted: Teams with the check unknown and the very character already there ("谢" there,
// "xiexie ␣ ⌫ ⌫ @") opens the list mid-line (the record wins, it cannot know what was before the pick).
//
// Assumptions: the flag is set for the Teams model with `TeamsAt.markStale` (the app's bundle id, here
// "com.microsoft.teams2"); a test that does not call it leaves it false. `there` text is set in the document directly.
// "Picked" with Space and with 1; every choosable magic key; both reads (`readable`, `macReads`).
@Suite(.serialized)
struct TeamsAtUnknownBeforeRunAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    enum Host: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case chrome, slack, held
        var testDescription: String { rawValue }
    }

    /// A field of `app` whose password-field check gives no answer (`held`: not yet), `there` already in it.
    static func unknown(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language, app: String,
                        wakesTree: Bool = false, held: Bool = false, there: String = "") throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        let host = typist.host
        if held { host.fieldReadsWait = true } else { host.cannotTellPasswordField = true }
        host.app = app
        host.session.services.wakesTree = { _ in wakesTree }
        host.focus()
        if shows != .truthful { TeamsAt.markStale(typist) }
        try Magic.check(typist.rig, types: input)
        host.document = there
        return typist
    }

    static func truthfulHost(_ kind: Host, _ field: Magic.Field, trigger: String, input: Language, there: String) throws -> Typist {
        switch kind {
        case .chrome: return try unknown(field, .truthful, trigger: trigger, input: input, app: "com.google.Chrome", there: there)
        case .slack: return try unknown(field, .truthful, trigger: trigger, input: input, app: "com.tinyspeck.slackmacgap",
                                        wakesTree: true, there: there)
        case .held: return try unknown(field, .truthful, trigger: trigger, input: input, app: "com.example.editor", held: true, there: there)
        }
    }

    /// "谢" there, "xiexie ␣ ⌫ ⌫ @" is "谢@", no list, in a truthful host with no off-path read. Fails on eff34839: the
    /// record, knowing nothing of what was before the pick, wins over the field and the list opens mid-line.
    @Test(arguments: Backspace.reads, Host.allCases)
    func aTruthfulHostKeepsTheCharacterThere(field: Magic.Field, host: Host) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let typist = try Self.truthfulHost(host, field, trigger: trigger, input: .chinese, there: "谢")
                typist.type("xiexie")
                typist.rig.press(pick)
                try #require(typist.host.document == "谢谢谢" && typist.rig.idle, "\(field), \(host): \(typist.state)")
                TeamsAt.backspace(2, in: typist)
                try #require(typist.host.document == "谢", "\(field), \(host): \(typist.state)")
                typist.magicKey()
                #expect(!typist.listOpen && typist.host.document == "谢" + Magic.character(trigger, in: .chinese),
                        "\(field), \(host), 谢 there: xiexie \(name) ⌫ ⌫ \(trigger): \(typist.state)")
            }
        }
    }

    /// Control (Core #19, passes on release-0.7.9 and eff34839): the typed-in run keeps its behaviour, the flag false: "a"
    /// there, "aa" typed, ⌫ ⌫, the magic key: "a@", no list, where the field tells the character before the caret with the
    /// key (`readable`). Measured: where it is read as the Mac reads it (`macReads`) and no off-path read can be made, the
    /// list opens on release-0.7.9 already (a known limit of Core #19: what was before the run is not known); not asserted,
    /// and whatever it does must stay as it is.
    @Test(arguments: [Magic.Field.readable], Host.allCases)
    func aTypedRunKeepsItsBehaviour(field: Magic.Field, host: Host) throws {
        for trigger in Magic.allTriggers {
            let typist = try Self.truthfulHost(host, field, trigger: trigger, input: .english, there: "a")
            typist.type("aa")
            TeamsAt.backspace(2, in: typist)
            typist.magicKey()
            #expect(!typist.listOpen && typist.host.document == "a" + trigger,
                    "\(field), \(host): a there, a a ⌫ ⌫ \(trigger): \(typist.state)")
        }
    }

    // MARK: - The Teams model with the check unknown, the flag true: the record wins

    /// Teams (the flag true, tree asleep, no read): empty box, "nihao ␣ ⌫ ⌫ @" opens the list; "nihao ␣ ⌫ ⌫ ⌫ @" opens it
    /// too (decision b without a read); "nihao ␣ ⌫ @" is the key's own character after 你, no list.
    @Test(arguments: Backspace.reads, Shows.behind)
    func teamsWithNoReadTheRecordWins(field: Magic.Field, shows: Shows) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                for (count, opens) in [(2, true), (3, true), (1, false)] {
                    let typist = try Self.unknown(field, shows, trigger: trigger, input: .chinese, app: "com.microsoft.teams2")
                    typist.type("nihao")
                    typist.rig.press(pick)
                    try #require(typist.host.document == "你好", "\(field), \(shows): \(typist.state)")
                    TeamsAt.backspace(count, in: typist)
                    typist.magicKey()
                    let said = "\(field), \(shows), the check unknown: nihao \(name) ⌫×\(count) \(trigger): \(typist.state)"
                    if opens {
                        #expect(typist.listOpen, "\(said)")
                    } else {
                        #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(said)")
                    }
                }
            }
        }
    }
}
