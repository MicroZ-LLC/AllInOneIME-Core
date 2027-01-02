import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct LanguagePackNextStartTests {
    static let zh = LanguagePack.chinesePinyin
    let packs = LanguagePackSwitchOwnTests()
    var store: LanguagePackStore { packs.store }

    var shell: LanguagePackShell {
        var shell = LanguagePackShell(config: { Config.fresh }, untilQuiet: { false }, types: nil, reload: {
            Issue.record("switched while it runs")
        }, freeBytes: { _ in nil })
        shell.atNextStart = true
        return shell
    }

    func prepared(_ version: String) async throws {
        try await packs.installOld()
        try packs.lib.serveIndex([try packs.publish(version)])
        guard case let .prepared(record) = await packs.run(shell) else { Issue.record("not prepared"); return }
        #expect(record.version == version && packs.version == "1.0.0")
        #expect(store.preparedForNextStart(Self.zh) == record)
    }

    @Test func aNewVersionWaitsForTheNextStart() async throws {
        defer { packs.lib.cleanUp() }
        try await prepared("1.1.0")
        let loaded = packs.downloads
        guard case .prepared = await packs.run(shell, at: LanguagePackSwitchOwnTests.later) else { Issue.record("not kept"); return }
        #expect(packs.downloads == loaded)
        guard case let .onTrial(record) = store.beforeStart(Self.zh) else { Issue.record("not switched"); return }
        #expect(record.version == "1.1.0" && packs.version == "1.1.0" && store.preparedForNextStart(Self.zh) == nil)
        store.passedTrial(Self.zh)
        #expect(packs.names == ["zh-pinyin"] && store.beforeStart(Self.zh) == .asItWas, "\(packs.names)")
    }

    @Test func aVersionThatDidNotPassGoesBackAtTheNextStart() async throws {
        defer { packs.lib.cleanUp() }
        try await prepared("1.1.0")
        _ = store.beforeStart(Self.zh)
        #expect(store.beforeStart(Self.zh) == .wentBack && packs.version == "1.0.0")
        #expect(store.beforeStart(Self.zh) == .asItWas)
        #expect(await packs.run(shell, at: LanguagePackSwitchOwnTests.later) == .upToDate)
        #expect(try await packs.click(shell).version == "1.1.0" && packs.version == "1.0.0")
        guard case .onTrial = store.beforeStart(Self.zh) else { Issue.record("not tried again"); return }
    }

    @Test func aPackIsRemovedAtTheNextStart() async throws {
        defer { packs.lib.cleanUp() }
        try await prepared("1.1.0")
        try store.removeAtNextStart(Self.zh)
        #expect(store.removesAtNextStart(Self.zh) && packs.version == "1.0.0")
        #expect(store.beforeStart(Self.zh) == .removed)
        #expect(packs.names.allSatisfy { $0.contains(".removing-") }, "\(packs.names)")
    }

    @Test func aPackAddedBackBeforeTheNextStartStays() async throws {
        defer { packs.lib.cleanUp() }
        try await packs.installOld()
        try store.removeAtNextStart(Self.zh)
        store.keepAfterAll(Self.zh)
        #expect(store.beforeStart(Self.zh) == .asItWas && packs.version == "1.0.0" && packs.names == ["zh-pinyin"])
    }

    @Test func aFirstDownloadIsThereAtOnce() async throws {
        defer { packs.lib.cleanUp() }
        try packs.lib.serveIndex([try packs.publish("1.1.0")])
        var first = LanguagePackShell(config: { Config.fresh }, untilQuiet: { false }, types: nil, reload: {}, freeBytes: { _ in nil })
        first.atNextStart = true
        #expect(try await packs.click(first).version == "1.1.0" && packs.version == "1.1.0")
    }
}
