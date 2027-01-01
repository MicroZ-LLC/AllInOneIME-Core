import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsStartTests {
    func rig(_ chinese: ChineseSetup, pack: LanguagePackSettings.State = .installed, typed: Locked<[String]> = Locked(initialState: [])) throws -> SettingsRig {
        let rig = try SettingsRig()
        rig.service.start = StartSettings(chinese: chinese) { text in typed.withLock { $0.append(text) } }
        rig.service.languagePacks = [.chinese: LanguagePackSettings(state: { pack }, install: { "No connection" })]
        return rig
    }

    @Test func onlyAHostWithAStartWindowHasItsFieldsAndWords() throws {
        let without = try SettingsRig().service.document()
        #expect(!without.sections.contains { $0.id == "start" } && !without.strings.keys.contains { $0.hasPrefix("start.") })
        let document = try rig(.none).service.document()
        #expect(document.sections.last?.id == "start" && document.strings["start.type"]?.contains("@") == true)
        #expect(document.field("start.chinese") == nil)
    }

    @Test func aWayFoundIsShownAndCanBeChanged() throws {
        let rig = try rig(.chosen(ChineseTyping(scheme: .full, characters: .simplified)))
        #expect(rig.set("start.chinese", .string("full simplified")) == nil)
        let field = try #require(rig.field("start.chinese"))
        #expect(field.value == .string("full simplified") && field.status?.hasSuffix("✓") == true && field.actions == nil)
        #expect(field.choices?.count == PinyinScheme.allCases.count)
        #expect(rig.set("start.chinese", .string("zhuyin taiwan")) == nil)
        #expect(rig.field("start.chinese")?.value == .string("zhuyin taiwan"))
        #expect(rig.field("pinyinScheme")?.value == .string("zhuyin"))
    }

    @Test func severalWaysFoundAreAskedAbout() throws {
        let typings = [ChineseTyping(scheme: .full, characters: .simplified), ChineseTyping(scheme: .wubi, characters: .simplified)]
        let rig = try rig(.ask(typings))
        #expect(rig.field("start.chinese")?.value == nil)
        #expect(rig.field("start.chinese")?.choices?.map(\.value) == [.string("full simplified"), .string("wubi simplified")])
        #expect(rig.set("start.chinese", .string("wubi simplified")) == nil)
        #expect(rig.field("start.chinese")?.value == .string("wubi simplified"))
    }

    @Test func aFailedDownloadIsTriedAgainFromTheLine() async throws {
        let rig = try rig(.chosen(ChineseTyping(scheme: .full, characters: .simplified)), pack: .failed("No connection"))
        #expect(rig.field("start.chinese")?.actions == ["retry"] && rig.field("start.chinese")?.help == "No connection")
        #expect(await rig.perform("start.chinese", "retry")?.message == "No connection")
    }

    @Test func anExampleIsTypedByTheHost() throws {
        let typed = Locked<[String]>(initialState: [])
        let rig = try rig(.none, typed: typed)
        let items = try #require(rig.field("start.try")?.items)
        #expect(items.map(\.title) == StartSettings.examples.map { "@" + $0 })
        _ = rig.service.performNow(SettingsAction(field: "start.try", name: "start.type", item: items[0].id))
        _ = rig.service.performNow(SettingsAction(field: "start.try", name: "start.type"))
        #expect(typed.withLock { $0 } == ["200*15%", ""])
    }
}
