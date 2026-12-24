import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtNoReadWithTheKeyAcceptanceTests {
    typealias Magic = TeamsAt.Magic

    static let aRead: FieldContext.Parts = [.beforeCaret, .text]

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
