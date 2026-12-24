import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsSourcesAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let fixtureMatches = ["#6001", "#6002", "#6003", "#6004", "#6005", "#6007", "#6090", "#6800", "#9001", "#6066", "#6070"]
    static let allRows = ["#7001", "#7002", "#7090", "#7100", "#789"]

    @Test func theListAndTheQueryMerge() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.runtime.query("70", items: [SuggestionsItems.issue(7066, "Filed a minute ago"),
                                              SuggestionsItems.issue(7001, "From the query")])
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            field.idle()
            #expect(world.runtime.queries.isEmpty, "one character after the prefix: no query yet (\(world.runtime.queries))")
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7066"]), "\(field.issuesShown)")
            #expect(world.runtime.queries == ["70"], "only the part after the prefix (\(world.runtime.queries))")
            let first = try #require(field.rows.first)
            #expect(!(first.text + first.comment).contains("From the query"), "the list's item, not the query's again")
        }
    }

    @Test func aNewerTokenCancelsTheQueryInFlight() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.runtime.query("70", items: [SuggestionsItems.issue(7066, "Late")])
            world.runtime.query("80", items: [SuggestionsItems.issue(8070, "Current")])
            world.runtime.holdQueries = true
            let field = world.field()
            field.type("#70")
            #expect(field.settle { world.runtime.waiting == ["70"] }, "\(world.runtime.waiting)")
            field.type(" #80")
            #expect(field.settle { world.runtime.queries.contains("80") }, "\(world.runtime.queries)")
            #expect(field.settle { world.runtime.cancelled.contains("70") }, "the older query is cancelled (\(world.runtime.cancelled))")
            world.runtime.release("80")
            world.runtime.release("70")
            #expect(field.waitForIssues(["#8001", "#8070"]), "\(field.issuesShown)")
            field.idle()
            #expect(!field.issuesShown.contains("#7066"))
        }
    }

    @Test func queryAnswersAreCachedPerPrefixAndFilteredAsYouType() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let found = [SuggestionsItems.issue(7060, "Sixty"), SuggestionsItems.issue(7007, "Seven"),
                         SuggestionsItems.issue(7099, "Ninety-nine")]
            world.runtime.query("70", items: found)
            world.runtime.query("700", items: [SuggestionsItems.issue(7007, "Seven")])
            let field = world.field()
            field.type("#70")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7060", "#7007"]), "5 rows shown: \(field.issuesShown)")
            #expect(field.footer.contains("1–5 / 6"), "of 6, up to 100: \(field.footer)")
            for _ in 1...5 { field.press(SuggestionKeys.down) }
            #expect(field.issuesShown == ["#7002", "#7090", "#7060", "#7007", "#7099"], "↓ scrolls the sixth in: \(field.issuesShown)")
            field.type("0")
            #expect(field.issuesShown == ["#7001", "#7002", "#7007"], "filtered at once, before any answer: \(field.issuesShown)")
            field.idle()
            #expect(field.issuesShown == ["#7001", "#7002", "#7007"], "\(field.issuesShown)")
            field.type(" #70")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7060", "#7007"]), "\(field.issuesShown)")
            #expect(world.runtime.queries.filter { $0 == "70" }.count == 1, "\"70\" asked once: \(world.runtime.queries)")
        }
    }

    @Test func aSourceWithoutQueryIsNeverQueried() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(manifest: SuggestionsPlugins.githubManifest(query: false))
            let field = world.field()
            field.type("#7009")
            field.idle()
            #expect(world.runtime.queries.isEmpty)
            #expect(world.runtime.loads.count == 1)
        }
    }

    static func found(_ numbers: [Int]) -> [CompletionItem] { numbers.map { SuggestionsItems.issue($0, "Found \($0)") } }

    @Test func aQueryIsAskedAgainOnlyWhenTheKeptAnswersLeaveFewerThanFiveRows() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            let found = Self.found(Array(7001...7008))
            world.runtime.query("70", items: found)
            world.runtime.query("7001", items: Self.found([7001]))
            let matches = found.map(\.match)
            let field = world.field()
            field.type("#70")
            #expect(field.settle { field.shown(matches) == ["#7001", "#7002", "#7003", "#7004", "#7005"] }, "\(field.rows.map(\.text))")
            #expect(world.runtime.queries == ["70"])
            field.type("0")
            field.idle(0.5)
            #expect(field.shown(matches) == ["#7001", "#7002", "#7003", "#7004", "#7005"], "\(field.rows.map(\.text))")
            #expect(world.runtime.queries == ["70"], "8 kept still match: nothing asked (\(world.runtime.queries))")
            field.type("1")
            #expect(field.settle { world.runtime.queries == ["70", "7001"] }, "one left: asked (\(world.runtime.queries))")
            #expect(field.settle { field.shown(matches) == ["#7001"] }, "\(field.rows.map(\.text))")
        }
    }

    @Test func aQueryAskedAgainWaitsForAPauseInTyping() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            let found = Self.found([7001, 7002, 7090, 7091, 7092])
            world.runtime.query("70", items: found)
            let field = world.field()
            field.type("#70")
            #expect(field.settle { field.shown(found.map(\.match)).count == 5 }, "\(field.rows.map(\.text))")
            #expect(world.runtime.queries == ["70"])
            field.type("0")
            field.idleWithoutTime(0.3)
            #expect(world.runtime.queries == ["70"], "\"#700\" leaves 2 rows, but no pause yet: \(world.runtime.queries)")
            field.type("1")
            field.idleWithoutTime(0.3)
            #expect(world.runtime.queries == ["70"], "\(world.runtime.queries)")
            field.pause(0.2)
            #expect(settleWithoutTime(field) { world.runtime.queries == ["70", "7001"] }, "after the pause, once: \(world.runtime.queries)")
            field.idle(0.5)
            #expect(world.runtime.queries == ["70", "7001"], "\(world.runtime.queries)")
        }
    }

    @Test func oneQueryAtATimeForASource() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            let found = Self.found([7001, 7002, 7090, 7091, 7092])
            world.runtime.query("70", items: found)
            world.runtime.query("7001", items: Self.found([7001]))
            world.runtime.holdQueries = true
            let field = world.field()
            field.type("#70")
            #expect(field.settle { world.runtime.waiting == ["70"] }, "\(world.runtime.waiting)")
            field.type("01")
            field.pause(0.2)
            field.idle(0.5)
            #expect(world.runtime.mostQueriesInFlight == 1, "\(world.runtime.mostQueriesInFlight) at once")
            world.runtime.holdQueries = false
            world.runtime.releaseAll()
            #expect(field.settle { field.shown(found.map(\.match)) == ["#7001"] }, "\(field.rows.map(\.text))")
            field.idle()
            #expect(world.runtime.mostQueriesInFlight == 1, "\(world.runtime.mostQueriesInFlight) at once")
        }
    }

    @Test func theListIsKeptForEveryField() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let one = world.field()
            one.type("#7")
            #expect(one.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            let other = world.field(app: "com.apple.TextEdit")
            other.type("#8")
            #expect(other.issuesShown == ["#8001"], "at once: \(other.issuesShown)")
            other.idle()
            #expect(world.runtime.loads.count == 1, "\(world.runtime.loads.count) loads")
        }
    }

    @Test func theListIsLoadedAgainOnceItsRefreshIsDue() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            #expect(world.runtime.loads.count == 1)
            world.clock.advance(10 * 60)
            field.fireTimers()
            field.type(" #7")
            field.idle()
            #expect(world.runtime.loads.count == 1, "not due yet: \(world.runtime.loads.count) loads")

            world.runtime.list("issues", items: [SuggestionsItems.issue(7055, "New since")] + SuggestionsItems.issues)
            world.runtime.holdLoads = true
            world.clock.advance(6 * 60)
            field.fireTimers()
            field.type(" #7")
            #expect(settleWithoutTime(field) { world.runtime.loads.count == 2 }, "due: \(world.runtime.loads.count) loads")
            #expect(field.issuesShown == ["#7001", "#7002", "#7090", "#7100", "#789"], "the old list meanwhile: \(field.issuesShown)")
            world.runtime.release("load:issues")
            field.type("0")
            #expect(field.waitForIssues(["#7055", "#7001", "#7002", "#7090"]), "the new list: \(field.issuesShown)")
        }
    }

    @Test func theFooterSaysTheListsAgeOnceOlderThanTenMinutes() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(fetchedAt: world.clock.now.addingTimeInterval(-2 * 3600 - 60))
            world.runtime.holdLoads = false
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            #expect(field.footer.contains("GitHub issues") && field.footer.contains("2 hr ago"), "\(field.footer)")

            let fresh = SuggestionsWorld()
            try fresh.github(fetchedAt: fresh.clock.now.addingTimeInterval(-5 * 60))
            let other = fresh.field()
            other.type("#7")
            #expect(other.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            #expect(other.footer.contains("GitHub issues") && !other.footer.contains("ago"), "5 minutes old: \(other.footer)")
        }
    }

    @Test func aListWithoutFetchedAtIsAsOldAsItsLoad() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            world.runtime.holdLoads = true
            world.clock.advance(3 * 3600)
            field.type(" #7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            #expect(field.footer.contains("3 hr ago"), "\(field.footer)")
            world.runtime.releaseAll()
        }
    }

    @Test func aSourceUnusedForSevenDaysStopsRefreshing() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            field.type(" ")
            var loadsAtSevenAndAHalfDays = 0
            for hour in 1...(8 * 24) {
                world.clock.advance(3600)
                field.fireTimers()
                field.settle(timeout: 0.05) { false }
                if hour == 7 * 24 + 12 { loadsAtSevenAndAHalfDays = world.runtime.loads.count }
            }
            #expect(world.runtime.loads.count == loadsAtSevenAndAHalfDays,
                    "no refresh past 7 days unused: \(loadsAtSevenAndAHalfDays) → \(world.runtime.loads.count)")
            let before = world.runtime.loads.count
            world.runtime.holdLoads = true
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "the old list: \(field.issuesShown)")
            #expect(field.footer.contains("ago"), "its age: \(field.footer)")
            #expect(field.settle { world.runtime.loads.count == before + 1 }, "loaded again on use")
            world.runtime.releaseAll()
        }
    }

    @discardableResult
    func use(_ field: SuggestionsField, untilLoads loads: Int, timeout: TimeInterval? = nil) -> Bool {
        field.fireTimers()
        field.type(" #7")
        let loaded = { field.world.runtime.loads.count >= loads }
        return timeout.map { field.settle(timeout: $0, until: loaded) } ?? settleWithoutTime(field, until: loaded)
    }

    @Test func failuresBackOffAndTheFifthInARowPausesTheSource() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.settle { world.lastStatus?.items == SuggestionsItems.issues.count }, "\(String(describing: world.lastStatus))")
            world.runtime.list("issues", .failure("GitHub said 503"))
            world.clock.advance(16 * 60)
            #expect(use(field, untilLoads: 2), "the refresh is due: \(world.runtime.loads.count) loads")
            #expect(field.settle { world.lastStatus?.error != nil }, "\(String(describing: world.lastStatus))")
            for (failure, backOff) in [(1, 60.0), (2, 5 * 60), (3, 30 * 60), (4, 2 * 3600)] {
                let loads = world.runtime.loads.count
                world.clock.advance(backOff - 20)
                use(field, untilLoads: loads + 1, timeout: 0.5)
                #expect(world.runtime.loads.count == loads, "failure \(failure): no load within \(Int(backOff)) s")
                let told = world.statuses.withLock { $0.count }
                world.clock.advance(40)
                #expect(use(field, untilLoads: loads + 1), "failure \(failure): a load after \(Int(backOff)) s (\(world.runtime.loads.count))")
                #expect(settleWithoutTime(field) { world.statuses.withLock { $0.count } > told }, "failure \(failure): the next failure is taken in")
                #expect(field.waitForIssues(Self.allRows), "failure \(failure): the old list (\(field.issuesShown))")
            }
            #expect(world.runtime.loads.count == 6, "1 load and 5 failures: \(world.runtime.loads.count)")
            #expect(field.settle { world.lastStatus?.paused == true }, "\(String(describing: world.lastStatus))")
            let status = try #require(world.lastStatus)
            #expect(status.paused && status.error?.isEmpty == false, "\(status)")
            #expect(status.items == SuggestionsItems.issues.count, "the old list's items: \(status)")
            for _ in 1...3 {
                world.clock.advance(7 * 3600)
                use(field, untilLoads: 7, timeout: 0.3)
            }
            #expect(world.runtime.loads.count == 6, "paused: no load 21 h later (\(world.runtime.loads.count))")
            #expect(field.waitForIssues(Self.allRows), "the old list: \(field.issuesShown)")
        }
    }

    static let issuesSource = CompletionSourceKey(plugin: "github", source: "issues")

    @discardableResult
    func settleWithoutTime(_ field: SuggestionsField, until condition: () -> Bool) -> Bool {
        defer { field.noteTimers() }
        return field.host.settle(until: condition)
    }

    func useWithoutTime(_ field: SuggestionsField) -> Bool {
        field.fireTimers()
        field.type(" #7")
        return field.world.store.lastLoadStarted(Self.issuesSource) == field.world.clock.now
    }

    func failUntilPaused(_ field: SuggestionsField) {
        let world = field.world
        world.runtime.list("issues", .failure("GitHub said 503"))
        for failure in 1...5 {
            world.clock.advance(2 * 3600 + 60)
            let (loads, told) = (world.runtime.loads.count, world.statuses.withLock { $0.count })
            guard useWithoutTime(field) else {
                Issue.record("failure \(failure): no load once the back-off was over (\(String(describing: world.lastStatus)))")
                return
            }
            #expect(settleWithoutTime(field) { world.runtime.loads.count == loads + 1 && world.statuses.withLock { $0.count } > told },
                    "failure \(failure): the load and its failure taken in (\(world.runtime.loads.count) loads)")
        }
    }

    enum Resume: String, CaseIterable, Sendable {
        case refreshNow, pluginUpdate, aDayLater
    }

    @Test(arguments: Resume.allCases)
    func aPausedSourceResumes(_ resume: Resume) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(settleWithoutTime(field) { field.issuesShown == Self.allRows }, "\(field.issuesShown)")
            failUntilPaused(field)
            let loads = world.runtime.loads.count
            #expect(loads == 6 && world.lastStatus?.paused == true, "\(loads) loads, \(String(describing: world.lastStatus))")
            world.clock.advance(3600)
            #expect(!useWithoutTime(field), "paused: no load an hour later")
            #expect(world.runtime.loads.count == loads, "paused")

            world.runtime.list("issues", items: [SuggestionsItems.issue(7055, "New since")] + SuggestionsItems.issues)
            switch resume {
            case .refreshNow:
                world.switches.refreshes = [CompletionSourceRefresh(plugin: "github", source: "issues", requested: world.clock.now)]
                field.host.send(.configChanged)
            case .pluginUpdate:
                let manifest = SuggestionsPlugins.githubManifest().replacingOccurrences(of: #""version": "1.0.0""#, with: #""version": "1.1.0""#)
                world.plugins = [try #require(try SuggestionsPlugins.install(manifest, in: world.folder))]
                field.host.send(.configChanged)
            case .aDayLater:
                world.clock.advance(24 * 3600)
            }
            try #require(useWithoutTime(field) && settleWithoutTime(field) { world.runtime.loads.count == loads + 1 },
                         "\(resume): loaded again (\(world.runtime.loads.count))")
            field.type("0")
            #expect(settleWithoutTime(field) { field.issuesShown == ["#7055", "#7001", "#7002", "#7090"] },
                    "\(resume): the new list (\(field.issuesShown))")
            #expect(settleWithoutTime(field) { world.lastStatus?.paused == false && world.lastStatus?.error == nil },
                    "\(resume): \(String(describing: world.lastStatus))")
        }
    }

    @Test func refreshNowLoadsTheListAgainOnce() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(Self.allRows))
            #expect(world.runtime.loads.count == 1)
            world.clock.advance(60)
            world.runtime.list("issues", items: [SuggestionsItems.issue(7055, "New since")] + SuggestionsItems.issues)
            world.switches.refreshes = [CompletionSourceRefresh(plugin: "github", source: "issues", requested: world.clock.now)]
            field.host.send(.configChanged)
            #expect(use(field, untilLoads: 2), "\(world.runtime.loads.count) loads")
            field.type("0")
            #expect(field.waitForIssues(["#7055", "#7001", "#7002", "#7090"]), "\(field.issuesShown)")
            world.clock.advance(60)
            field.host.send(.configChanged)
            use(field, untilLoads: 3, timeout: 0.5)
            #expect(world.runtime.loads.count == 2, "the same request again: \(world.runtime.loads.count) loads")
        }
    }

    static func files(in folder: URL) -> [URL] {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return all.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }

    @Test func theListIsCachedOnDiskForTheUserOnlyAndDeletedWhenDisabled() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let cache = world.folder.appendingPathComponent("cache", isDirectory: true)
            world.cacheFolder = cache
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.settle { !Self.files(in: cache).isEmpty }, "cached in \(cache.path)")
            for file in Self.files(in: cache) {
                let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
                #expect(permissions == 0o600, "\(file.lastPathComponent): \(String(permissions ?? 0, radix: 8))")
            }

            let next = SuggestionsWorld()
            next.cacheFolder = cache
            next.plugins = world.plugins
            next.switches = world.switches
            next.runtime.list("issues", .failure("offline"))
            next.runtime.holdLoads = true
            next.clock.advance(20 * 60)
            let launched = next.field()
            launched.type("#7")
            #expect(launched.waitForIssues(Self.allRows), "the next launch: \(launched.issuesShown)")
            #expect(launched.settle { next.runtime.waiting == ["load:issues"] }, "the list is old, so it loads: \(next.runtime.waiting)")
            #expect(launched.issuesShown == Self.allRows, "while it loads: \(launched.issuesShown)")
            next.runtime.releaseAll()
            #expect(settleWithoutTime(launched) { next.lastStatus?.error != nil }, "the failed load: \(String(describing: next.lastStatus))")
            #expect(launched.issuesShown == Self.allRows, "once the load failed: \(launched.issuesShown)")

            world.disable("github", "issues")
            field.host.send(.configChanged)
            field.type(" #7")
            #expect(field.settle { Self.files(in: cache).isEmpty }, "disabled: \(Self.files(in: cache).map(\.lastPathComponent))")
        }
    }

    @Test func aFailureIsToldAndTheNextGoodLoadClearsIt() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.runtime.list("issues", .failure("GitHub said 503"))
            let field = world.field()
            field.type("#7")
            #expect(field.settle { world.lastStatus?.error != nil }, "\(String(describing: world.lastStatus))")
            #expect(field.issuesShown.isEmpty, "no list yet")
            world.runtime.list("issues", items: SuggestionsItems.issues)
            world.clock.advance(24 * 3600)
            field.fireTimers()
            field.type(" #7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(field.issuesShown)")
            #expect(field.settle { world.lastStatus?.error == nil && world.lastStatus?.items == SuggestionsItems.issues.count },
                    "\(String(describing: world.lastStatus))")
            #expect(world.lastStatus?.refreshed == world.clock.now, "when: \(String(describing: world.lastStatus))")
        }
    }

    @Test func theLoadAndTheQueryHaveTheirTimeouts() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let manifest = SuggestionsPlugins.githubManifest().replacingOccurrences(of: #""script": "main.js","#,
                                                                                   with: #""script": "main.js", "timeoutSeconds": 15,"#)
            try world.github(manifest: manifest)
            let field = world.field()
            field.type("#70")
            #expect(field.settle { !world.runtime.loads.isEmpty && !world.runtime.queryCalls.isEmpty })
            #expect(world.runtime.loads.first?.timeout == 15, "\(String(describing: world.runtime.loads.first?.timeout))")
            let query = try #require(world.runtime.queryCalls.first)
            #expect(query.timeout > 0 && query.timeout <= 3, "\(query.timeout)")

            let plain = SuggestionsWorld()
            let plugin = try plain.github()
            let other = plain.field()
            other.type("#7")
            #expect(other.settle { !plain.runtime.loads.isEmpty })
            #expect(plain.runtime.loads.first?.timeout == plugin.manifest.timeout, "the plugin's default (10 s)")
        }
    }

    @Test func theScriptIsToldItsSourceItsPreferencesAndTheLanguage() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.preferenceValues.withLock { $0["github"] = ["token": "ghp_exampletoken0000"] }
            let field = world.field()
            field.type("#70")
            #expect(field.settle { !world.runtime.loads.isEmpty && !world.runtime.queryCalls.isEmpty })
            for call in world.runtime.loads + world.runtime.queryCalls {
                #expect(call.context == CompletionContext(source: "issues",
                                                          preferences: ["repos": "octo-org/octo-repo", "token": "ghp_exampletoken0000"],
                                                          language: .english), "\(call.context)")
                #expect(call.plugin.name == "github" && call.source.name == "issues")
            }

            let chinese = SuggestionsWorld()
            chinese.config.uiLanguage = "zh-Hans"
            try chinese.github()
            let zh = chinese.field()
            zh.type("#7")
            #expect(zh.settle { !chinese.runtime.loads.isEmpty })
            #expect(chinese.runtime.loads.first?.context.language == .chinese)
        }
    }

    @Test func aGoodListAndQueryFromThePluginShowAsRows() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            world.runtime.list("issues", .output(try SuggestionsFixtures.output("good-list")))
            world.runtime.query("60", .output(try SuggestionsFixtures.output("good-query")))
            let field = world.field()
            field.type("#6")
            #expect(field.settle { field.shown(Self.fixtureMatches) == ["#6001", "#6007", "#6090", "#6800"] },
                    "\(field.rows.map(\.text))")
            #expect(field.footer.contains("2 hr ago"), "fetchedAt was 2 hours ago: \(field.footer)")
            #expect(field.rows.contains { ($0.text + $0.comment).contains("Settings: a switch per app") }, "titles are shown")
            field.type("0")
            #expect(field.settle { field.shown(Self.fixtureMatches) == ["#6001", "#6007", "#6090", "#6066"] },
                    "\(field.rows.map(\.text))")
        }
    }

    @Test(arguments: ["items", "bytes"])
    func anOversizedListIsRefusedAndTheOldOneKept(_ what: String) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            world.runtime.list("issues", .output(what == "items" ? SuggestionsFixtures.tooManyItems() : SuggestionsFixtures.tooManyBytes()))
            world.clock.advance(24 * 3600)
            field.fireTimers()
            field.type(" #7")
            #expect(field.settle { world.runtime.loads.count == 2 })
            #expect(field.settle { world.lastStatus?.error != nil }, "Settings hears why: \(String(describing: world.lastStatus))")
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "the old list: \(field.issuesShown)")
            #expect(world.lastStatus?.items == SuggestionsItems.issues.count)

            let first = SuggestionsWorld()
            try first.github()
            first.runtime.list("issues", .output(what == "items" ? SuggestionsFixtures.tooManyItems() : SuggestionsFixtures.tooManyBytes()))
            let empty = first.field()
            empty.type("#1")
            #expect(empty.settle { first.lastStatus?.error != nil })
            #expect(empty.shown(["#1", "#10", "#11", "#12", "#13", "#14", "#15", "#16", "#17", "#18", "#19"]).filter { $0 != "?" }.isEmpty,
                    "none of it shows: \(empty.rows.map(\.text))")
        }
    }

    enum NotAnObjectWithItems: String, CaseIterable, Sendable {
        case itemsNotAList, anArray, noItems, null, notJSON
    }

    @Test(arguments: NotAnObjectWithItems.allCases)
    func anOutputThatIsntAnObjectWithAnItemsArrayIsAFailure(_ output: NotAnObjectWithItems) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(Self.allRows))
            let data: Data
            switch output {
            case .itemsNotAList: data = try SuggestionsFixtures.output("not-a-list")
            case .anArray: data = Data(##"[{ "match": "#7066", "title": "In an array" }]"##.utf8)
            case .noItems: data = Data(##"{ "list": [{ "match": "#7066", "title": "Under another key" }] }"##.utf8)
            case .null: data = Data("null".utf8)
            case .notJSON: data = Data("#7066 In plain text".utf8)
            }
            world.runtime.list("issues", .output(data))
            world.clock.advance(24 * 3600)
            field.fireTimers()
            field.type(" #7")
            #expect(field.settle { world.runtime.loads.count == 2 && world.lastStatus?.error != nil },
                    "\(output): \(String(describing: world.lastStatus))")
            #expect(field.waitForIssues(Self.allRows), "\(output): the old list (\(field.issuesShown))")
            #expect(world.lastStatus?.items == SuggestionsItems.issues.count)
        }
    }

    @Test func controlBidiAndZeroWidthCharactersAreNeverShownOrInserted() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            world.runtime.list("issues", .output(try SuggestionsFixtures.output("control-characters")))
            let field = world.field(app: SuggestionsApps.slack)
            field.type("#60")
            #expect(field.settle { field.shown(Self.fixtureMatches) == ["#6001", "#6007", "#6090"] }, "\(field.rows.map(\.text))")
            for row in field.rows {
                #expect(!Self.hasHiddenCharacters(row.text) && !Self.hasHiddenCharacters(row.comment),
                        "\(row.text.unicodeScalars.map { String($0.value, radix: 16) }) \(row.comment.unicodeScalars.map { String($0.value, radix: 16) })")
            }
            #expect(field.rows.contains { ($0.text + $0.comment).contains("build") }, "the rest of the title shows")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document.hasPrefix("#6001"), "\(field.document)")
            #expect(!Self.hasHiddenCharacters(field.document), "\(field.document.unicodeScalars.map { String($0.value, radix: 16) })")
            #expect(field.document.contains("https://github.com/octo-org/octo-repo/issues/6001"), "\(field.document)")
        }
    }

    static func hasHiddenCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            switch $0.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }

    @Test func badItemsAreDroppedOneByOne() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            world.runtime.list("issues", .output(try SuggestionsFixtures.output("bad-matches")))
            let field = world.field()
            field.type("#6")
            #expect(field.settle { field.shown(Self.fixtureMatches) == ["#6001", "#6070"] }, "\(field.rows.map(\.text))")
            for token in [" #60", " #600"] {
                field.type(token)
                field.settle(timeout: 1) { !field.rows.isEmpty }
                #expect(!field.rows.contains { ($0.text + $0.comment).contains("BAD") }, "\(token): \(field.rows.map(\.text))")
            }
            #expect(field.settle { world.lastStatus?.items == 2 }, "\(String(describing: world.lastStatus))")
            #expect(world.lastStatus?.error == nil && world.lastStatus?.paused == false, "\(String(describing: world.lastStatus))")
            #expect(world.runtime.loads.count == 1)
        }
    }

    @Test func hiddenCharactersAreTakenOutBeforeTheMatchIsChecked() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            world.runtime.list("issues", .output(try SuggestionsFixtures.output("stripped-matches")))
            let field = world.field()
            field.type("#60")
            #expect(field.settle { field.shown(Self.fixtureMatches) == ["#6002", "#6003", "#6004"] }, "\(field.rows.map(\.text))")
            #expect(!field.rows.contains { ($0.text + $0.comment).contains("BAD") }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#6002", "\(field.document.unicodeScalars.map { String($0.value, radix: 16) })")
        }
    }

    @Test func aMatchListedTwiceShowsOnce() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [])
            world.runtime.list("issues", .output(try SuggestionsFixtures.output("duplicates")))
            let field = world.field()
            field.type("#60")
            #expect(field.settle { field.shown(Self.fixtureMatches) == ["#6001", "#6007", "#6090"] }, "\(field.rows.map(\.text))")
            #expect(field.rows.contains { ($0.text + $0.comment).contains("first of 6007") })
            #expect(!field.rows.contains { ($0.text + $0.comment).contains("second") }, "\(field.rows.map(\.text))")
        }
    }
}
