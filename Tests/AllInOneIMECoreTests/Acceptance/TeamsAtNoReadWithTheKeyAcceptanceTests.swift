import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Guard for the lead's decision on Core PR #19 (commit aae8717b): no key asks the field more than it did on
// release-0.7.9. What is before a run is read off the key's path (`SessionOutput.readBeforeRun`, answered by
// `SessionEvent.beforeRun`), never with the key: a read on a key's path costs 0.55 s a key on a slow host such as Teams.
// So the keys that put pinyin in (Space, the digit 1, Return), and Return and Tab with the clipboard-history list open, do
// not ask for `.beforeCaret` or `.text`, however the text they put in is remembered.
//
// Measured at d92d11a6 (release-0.7.9's behaviour for these keys, 2026-12-18): each asks for nothing but what it asked
// before (secure input, the password-field state); the cases below are exactly those. Passes there; must keep passing.
//
// Assumptions: a fresh field (the record knows nothing), no password field (the read off the path may be made), Chinese
// input with "nihao" composed; asked through the public `session.fieldWants(for:given:)` until it wants nothing more
// (`FakeHost.context(wantedFor:)`), and once with only `.secure` given, as neighbouring tests do. The `macReads` field
// answers `readBeforeRun` once the key is answered (`FakeHost.tellBeforeRun`), so a fix has the off-path read to rely on.
@Suite(.serialized)
struct TeamsAtNoReadWithTheKeyAcceptanceTests {
    typealias Magic = TeamsAt.Magic

    static let aRead: FieldContext.Parts = [.beforeCaret, .text]

    /// Space, 1 and Return with "nihao" composed ask for neither `.beforeCaret` nor `.text`.
    @Test(arguments: [Magic.Field.macReads, .readable])
    func theKeysThatPutPinyinInAskNothingMore(field: Magic.Field) throws {
        for (name, key) in [("␣", FakeHost.space), ("1", k("1")), ("⏎", FakeHost.enter)] {
            let rig = Magic.Rig(field, trigger: "@")
            try Magic.check(rig, types: .chinese)
            rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
            rig.type("nihao")
            try #require(rig.host.composer.isComposing, "the premise: nihao composed: \(rig.state)")
            let first = rig.host.session.fieldWants(for: key, given: FieldContext(read: .secure))
            let all = rig.host.context(wantedFor: key).read
            #expect(first.isDisjoint(with: Self.aRead), "nihao \(name): asked \(first) with only .secure given")
            #expect(all.isDisjoint(with: Self.aRead), "nihao \(name): asked \(all) in the end")
        }
    }

    /// With the clipboard-history list open, Return and Tab ask for neither.
    @Test(arguments: [Magic.Field.macReads, .readable], [Language.english, .chinese])
    func theClipboardListsKeysAskNothingMore(field: Magic.Field, input: Language) throws {
        for (name, key) in [("⏎", FakeHost.enter), ("⇥", FakeHost.tab)] {
            let rig = Magic.Rig(field, trigger: "@", input: input)
            try Magic.check(rig, types: input)
            let host = rig.host
            host.send(.passwordField(false, focus: host.session.fieldSession))
            host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
            host.clipboard = .text("hello world")
            host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
            host.keepClipboardHistory()
            rig.press(FakeHost.controlV)
            try #require(host.panel?.rows.first?.text == "hello world", "the premise: the list is open: \(rig.state)")
            let first = host.session.fieldWants(for: key, given: FieldContext(read: .secure))
            let all = host.context(wantedFor: key).read
            #expect(first.isDisjoint(with: Self.aRead), "⌃V \(name) in \(input): asked \(first) with only .secure given")
            #expect(all.isDisjoint(with: Self.aRead), "⌃V \(name) in \(input): asked \(all) in the end")
        }
    }
}
