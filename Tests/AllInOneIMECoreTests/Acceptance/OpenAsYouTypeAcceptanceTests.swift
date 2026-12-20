import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct OpenAsYouTypeAcceptanceTests {
    typealias Suite = OpenAsYouTypeAcceptanceTests

    static let safari = SearchResult(name: "Safari", path: "/Applications/Safari.app")
    static let slack = SearchResult(name: "Slack", path: "/Applications/Slack.app")
    static let systemSettings = SearchResult(name: "System Settings", path: "/System/Applications/System Settings.app",
                                             chineseName: "系统设置")
    static let wechat = SearchResult(name: "WeChat", path: "/Applications/WeChat.app", chineseName: "微信")
    static let documents = SearchResult(name: "Documents", path: "/Users/me/Documents", isFolder: true, chineseName: "文稿")
    static let downloads = SearchResult(name: "Downloads", path: "/Users/me/Downloads", isFolder: true, chineseName: "下载")
    static let desktop = SearchResult(name: "Desktop", path: "/Users/me/Desktop", isFolder: true, chineseName: "桌面")

    static let sales = SearchResult(name: "sales.xlsx", path: "/Users/me/Documents/sales.xlsx")
    static let safety = SearchResult(name: "safety.pdf", path: "/Users/me/Downloads/safety.pdf")
    static let safeguard = SearchResult(name: "safeguard.txt", path: "/Users/me/Documents/safeguard.txt")
    static let samples = SearchResult(name: "Samples", path: "/Users/me/Samples", isFolder: true)

    static func file(_ text: String) -> SearchResult { SearchResult(name: text + ".txt", path: "/Users/me/Notes/\(text).txt") }

    static let openedBefore = OpenHistory(entries: [samples, sales, safety].map {
        .init(path: $0.path, date: Date(timeIntervalSince1970: 1_800_000_000))
    })

    final class Memory: @unchecked Sendable {
        let apps = [Suite.safari, Suite.slack, Suite.systemSettings, Suite.wechat,
                    Suite.documents, Suite.downloads, Suite.desktop]
        let home = [Suite.desktop, Suite.documents, Suite.downloads]
        private let asked = Locked<[(query: String, history: OpenHistory)]>(initialState: [])

        var queries: [String] { asked.withLock { $0.map(\.query) } }
        var histories: [OpenHistory] { asked.withLock { $0.map(\.history) } }

        func results(_ query: String, _ history: OpenHistory) -> [SearchResult] {
            asked.withLock { $0.append((query, history)) }
            if query.hasPrefix("~/") {
                let start = query.dropFirst(2).lowercased()
                return home.filter { $0.name.lowercased().hasPrefix(start) }
            }
            let keywords = FileSearchRanking.keywords(in: query).map { $0.lowercased() }
            let opened = history.entries.map { SearchResult(name: ($0.path as NSString).lastPathComponent, path: $0.path) }
            return (opened + apps).filter { result in
                let words = ([result.name] + (result.chineseName.map { [$0] } ?? []))
                    .flatMap { $0.lowercased().split(separator: " ") }
                return !keywords.isEmpty && keywords.allSatisfy { keyword in words.contains { $0.hasPrefix(keyword) } }
            }
        }
    }

    final class Spotlight: @unchecked Sendable {
        struct Call {
            var text: String
            var asked: ContinuousClock.Instant
            var continuation: CheckedContinuation<[SearchResult], Never>?
            var answer: [SearchResult]?
            var stopped = false
        }

        struct State {
            var calls: [Call] = []
            var mostAtOnce = 0
        }

        private let state = Locked(initialState: State())

        var asked: [String] { state.withLock { $0.calls.map(\.text) } }
        var stopped: [String] { state.withLock { $0.calls.filter(\.stopped).map(\.text) } }
        var mostAtOnce: Int { state.withLock { $0.mostAtOnce } }

        func isSearching(_ text: String) -> Bool { state.withLock { $0.calls.contains { $0.text == text && $0.answer == nil } } }

        func askedAt(_ text: String) -> ContinuousClock.Instant? { state.withLock { $0.calls.last { $0.text == text }?.asked } }

        func search(_ text: String) async -> [SearchResult] {
            let index = state.withLock { state in
                state.calls.append(Call(text: text, asked: .now))
                state.mostAtOnce = max(state.mostAtOnce, state.calls.filter { $0.answer == nil }.count)
                return state.calls.count - 1
            }
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    let answer = state.withLock { state -> [SearchResult]? in
                        if let answer = state.calls[index].answer { return answer }
                        state.calls[index].continuation = continuation
                        return nil
                    }
                    if let answer { continuation.resume(returning: answer) }
                }
            } onCancel: {
                end(index, with: [], stopped: true)
            }
        }

        @discardableResult
        func answer(_ text: String, with results: [SearchResult]) -> Bool {
            let running = state.withLock { $0.calls.firstIndex { $0.text == text && $0.answer == nil } }
            guard let index = running else { return false }
            end(index, with: results)
            return true
        }

        func endAll() {
            let running = state.withLock { state in state.calls.indices.filter { state.calls[$0].answer == nil } }
            for index in running { end(index, with: []) }
        }

        private func end(_ index: Int, with results: [SearchResult], stopped: Bool = false) {
            let continuation = state.withLock { state -> CheckedContinuation<[SearchResult], Never>? in
                guard state.calls[index].answer == nil else { return nil }
                state.calls[index].answer = results
                state.calls[index].stopped = stopped
                defer { state.calls[index].continuation = nil }
                return state.calls[index].continuation
            }
            continuation?.resume(returning: results)
        }
    }

    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
        }
    }

    final class Field {
        let host: FakeHost
        let memory: Memory
        let spotlight: Spotlight

        init(history: OpenHistory = OpenHistory()) {
            let (settings, engine, memory, spotlight) = (Settings(), FakeEngine(), Memory(), Spotlight())
            (self.memory, self.spotlight) = (memory, spotlight)
            var services = SessionServices(loadSettings: { settings.config })
            services.levelOne = { .engine(engine) }
            services.programInstalled = { _ in true }
            services.loadOpenHistory = { history }
            services.instantResults = { query, history in memory.results(query, history) }
            services.searchFiles = { query, _ in await spotlight.search(query) }
            host = FakeHost(services: services)
            host.focus()
            host.type("@open ")
        }

        deinit { spotlight.endAll() }

        var rows: [String] { host.panel?.rows.map(\.text) ?? [] }
        var highlighted: String? {
            guard let panel = host.panel, let index = panel.highlighted, panel.rows.indices.contains(index) else { return nil }
            return panel.rows[index].text
        }

        func type(_ text: String) { host.type(text) }
        func press(_ key: KeyEvent) { host.press(key) }

        func takeAnswers() { host.settle { true } }

        func waitForSearch(_ text: String) -> Bool { host.settle { spotlight.isSearching(text) } }

        func answer(_ text: String, with results: [SearchResult]) -> Bool {
            guard waitForSearch(text) else { return false }
            spotlight.answer(text, with: results)
            return host.settle { rows == results.map(\.name) }
        }

        func wait(_ seconds: TimeInterval) { host.settle(timeout: seconds) { false } }
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    @Test func theFirstLetterListsWhatIsInMemoryOnTheSameKey() async {
        await inEnglish {
            let field = Field()
            field.type("s")
            #expect(field.memory.queries.last == "s", "\(field.memory.queries)")
            #expect(field.rows == ["Safari", "Slack", "System Settings"], "\(field.rows)")
            #expect(field.highlighted == "Safari", "the highlight starts on the first row")
            field.type("l")
            #expect(field.rows == ["Slack"], "the next key too: \(field.rows)")
        }
    }

    @Test func aSingleLetterIsSearchedOnlyWithReturn() async {
        await inEnglish {
            let field = Field()
            field.type("q")
            field.wait(0.2)
            #expect(field.spotlight.asked.isEmpty, "\(field.spotlight.asked)")
            field.press(FakeHost.enter)
            #expect(field.waitForSearch("q"), "\(field.spotlight.asked)")
            field.spotlight.answer("q", with: [Self.file("q")])
            #expect(field.host.settle { field.host.composer.phase == .choosing }, "\(field.host.composer.phase)")
        }
    }

    @Test func whatOpenOpenedBeforeIsListedFromTheFirstLetter() async {
        await inEnglish {
            let plan = "/Users/me/Work/quarterly plan.key"
            let history = OpenHistory(entries: [.init(path: plan, date: Date(timeIntervalSince1970: 1_800_000_000))])
            let field = Field(history: history)
            field.type("q")
            #expect(field.rows == ["quarterly plan.key"], "\(field.rows)")
            #expect(field.memory.histories.last == history, "what was opened before is handed to what answers at once")
        }
    }

    @Test func aPathListsItsFolderOnTheSameKey() async {
        await inEnglish {
            let field = Field()
            field.type("~/D")
            #expect(field.rows == ["Desktop", "Documents", "Downloads"], "\(field.rows)")
            field.type("oc")
            #expect(field.memory.queries.last == "~/Doc" && field.rows == ["Documents"], "\(field.memory.queries) \(field.rows)")
        }
    }

    @Test func theRowsThatStillMatchStayWhileSpotlightSearches() async {
        await inEnglish {
            let field = Field()
            field.type("sa")
            #expect(field.answer("sa", with: [Self.safari, Self.sales, Self.safety]), "\(field.rows)")
            field.type("f")
            #expect(field.rows == ["Safari", "safety.pdf"], "\(field.rows)")
            field.type("e")
            #expect(field.rows == ["safety.pdf"], "\(field.rows)")
        }
    }

    @Test func aRowStaysWhenTheNewWordIsInItsPath() async {
        await inEnglish {
            let report = SearchResult(name: "Q3 Report.pdf", path: "/Users/me/Budget/Q3 Report.pdf")
            let old = SearchResult(name: "report-old.txt", path: "/Users/me/Archive/report-old.txt")
            let field = Field()
            field.type("rep")
            #expect(field.answer("rep", with: [report, old]), "\(field.rows)")
            field.type(" bud")
            #expect(field.rows == ["Q3 Report.pdf"], "\(field.rows)")
        }
    }

    @Test func aRowStaysWhateverTheCaseAndAccents() async {
        await inEnglish {
            let menu = SearchResult(name: "Café Menu.pdf", path: "/Users/me/Documents/Café Menu.pdf")
            let cars = SearchResult(name: "Cars.numbers", path: "/Users/me/Documents/Cars.numbers")
            let field = Field()
            field.type("ca")
            #expect(field.answer("ca", with: [menu, cars]), "\(field.rows)")
            field.type("fe")
            #expect(field.rows == ["Café Menu.pdf"], "\(field.rows)")
            field.type(" MEN")
            #expect(field.rows == ["Café Menu.pdf"], "\(field.rows)")
        }
    }

    @Test func aRowStaysWhenTheNewWordIsInItsOtherName() async {
        await inEnglish {
            let preview = SearchResult(name: "Preview", path: "/System/Applications/Preview.app", chineseName: "预览")
            let prices = SearchResult(name: "prices.csv", path: "/Users/me/Documents/prices.csv")
            let field = Field()
            field.type("pr")
            #expect(field.answer("pr", with: [preview, prices]), "\(field.rows)")
            field.type(" 预")
            #expect(field.rows == ["Preview"], "\(field.host.composer.draft) \(field.rows)")
        }
    }

    @Test func thePlainOpenStateComesBackOnlyWhenNothingMatches() async {
        await inEnglish {
            let field = Field()
            field.type("sa")
            #expect(field.answer("sa", with: [Self.safari, Self.sales]), "\(field.rows)")
            field.type("l")
            #expect(field.rows == ["sales.xlsx"], "something still matches: \(field.rows)")
            field.type("x")
            #expect(field.host.panel != nil && field.rows.isEmpty, "nothing matches \"salx\": \(field.rows)")
        }
    }

    @Test func backspaceShowsTheResultsOfTheTextBeforeAtOnce() async {
        await inEnglish {
            let field = Field()
            field.type("sa")
            #expect(field.answer("sa", with: [Self.sales, Self.safari, Self.samples]), "\(field.rows)")
            field.type("f")
            #expect(field.answer("saf", with: [Self.safari, Self.safety]), "\(field.rows)")
            field.press(backspaceKey)
            #expect(["sales.xlsx", "Safari", "Samples"].allSatisfy(field.rows.contains), "\(field.rows)")
        }
    }

    @Test func theResultsOfTheLastTwentyTextsAreKept() async {
        await inEnglish {
            let field = Field()
            var (text, unanswered) = ("", [String]())
            for letter in "abcdefghijklmnopqrstu" {
                field.type(String(letter))
                text.append(letter)
                if text.count > 1, !field.answer(text, with: [Self.file(text)]) { unanswered.append(text) }
            }
            #expect(unanswered.isEmpty, "\(unanswered)")
            var missing: [String] = []
            for _ in 0..<19 {
                field.press(backspaceKey)
                text.removeLast()
                if !field.rows.contains(Self.file(text).name) { missing.append(text) }
            }
            #expect(missing.isEmpty, "\(missing)")
        }
    }

    @Test func spotlightIsAskedSoonAfterTheLastKey() async {
        await inEnglish {
            let field = Field()
            var (text, pauses) = ("s", [Duration]())
            field.type(text)
            for letter in ["a", "f", "e"] {
                field.type(letter)
                let typed = ContinuousClock.now
                text += letter
                #expect(field.waitForSearch(text), "\(field.spotlight.asked)")
                if let asked = field.spotlight.askedAt(text) { pauses.append(asked - typed) }
            }
            #expect(pauses.count == 3 && pauses.min().map { $0 < .milliseconds(100) } == true, "\(pauses)")
        }
    }

    @Test func spotlightSearchesOneTextAtATime() async {
        await inEnglish {
            let field = Field()
            for (keys, text) in [("sa", "sa"), ("f", "saf"), ("e", "safe")] {
                field.type(keys)
                #expect(field.waitForSearch(text), "\(field.spotlight.asked)")
            }
            #expect(field.spotlight.mostAtOnce == 1, "\(field.spotlight.mostAtOnce) at once")
            #expect(field.spotlight.stopped == ["sa", "saf"], "a new text stops the search before: \(field.spotlight.stopped)")
        }
    }

    @Test func spotlightsAnswerForTheTextReplacesTheList() async {
        await inEnglish {
            let field = Field()
            field.type("sa")
            #expect(field.rows == ["Safari"], "\(field.rows)")
            #expect(field.waitForSearch("sa"))
            field.spotlight.answer("sa", with: [Self.sales, Self.safari, Self.samples])
            #expect(field.host.settle { field.rows == ["sales.xlsx", "Safari", "Samples"] }, "its order: \(field.rows)")
            #expect(field.highlighted == "sales.xlsx")
        }
    }

    @Test func anAnswerForAnOlderTextRemovesNothingAndLeavesTheHighlight() async {
        await inEnglish {
            let safe = Self.file("safe")
            let field = Field()
            field.type("sa")
            #expect(field.answer("sa", with: [Self.safari, Self.sales, Self.safety, safe]), "\(field.rows)")
            field.type("f")
            #expect(field.rows == ["Safari", "safety.pdf", "safe.txt"], "\(field.rows)")
            #expect(field.waitForSearch("saf"))
            field.takeAnswers()
            field.spotlight.answer("saf", with: [Self.safari, Self.safeguard, Self.safety])
            field.host.waitForAnswer(timeout: 2) { if case .task = $0 { true } else { false } }
            field.type("e")
            #expect(field.rows == ["safety.pdf", "safe.txt"] && field.highlighted == "safety.pdf", "\(field.rows)")
            field.press(FakeHost.down)
            let shown = field.rows
            #expect(field.highlighted == "safe.txt", "\(shown)")
            field.takeAnswers()
            #expect(shown.allSatisfy(field.rows.contains), "nothing removed: \(field.rows)")
            #expect(field.highlighted == "safe.txt", "\(field.rows)")
            #expect(!field.rows.contains("Safari"), "only rows that match \"safe\" are added: \(field.rows)")
        }
    }

    @Test func theHighlightStaysOnThePickedResultAsRowsComeAndGo() async {
        await inEnglish {
            let picked = Field(history: Self.openedBefore)
            picked.type("sa")
            #expect(picked.rows == ["Samples", "sales.xlsx", "safety.pdf", "Safari"], "\(picked.rows)")
            picked.press(FakeHost.down)
            picked.press(FakeHost.down)
            #expect(picked.highlighted == "safety.pdf")
            #expect(picked.answer("sa", with: [Self.safeguard, Self.safari, Self.sales, Self.safety]), "\(picked.rows)")
            #expect(picked.highlighted == "safety.pdf", "the text is still \"sa\"")
            picked.press(FakeHost.enter)
            #expect(picked.host.opened == [Self.safety.path], "\(picked.host.opened)")
            let typed = Field()
            typed.type("sa")
            #expect(typed.answer("sa", with: [Self.safari, Self.sales, Self.safety]), "\(typed.rows)")
            typed.press(FakeHost.down)
            typed.press(FakeHost.down)
            #expect(typed.highlighted == "safety.pdf")
            typed.type("f")
            #expect(typed.rows == ["Safari", "safety.pdf"] && typed.highlighted == "Safari",
                    "a new search: the first row, though safety.pdf is still listed: \(typed.rows)")
        }
    }

    @Test func theHighlightGoesBackToTheFirstRowWhenItsResultIsGone() async {
        await inEnglish {
            let field = Field(history: Self.openedBefore)
            field.type("sa")
            field.press(FakeHost.down)
            #expect(field.highlighted == "sales.xlsx", "\(field.rows)")
            #expect(field.answer("sa", with: [Self.safari, Self.safety]), "\(field.rows)")
            #expect(field.highlighted == "Safari", "sales.xlsx is gone: back on the first row")
        }
    }

    @Test func returnOpensTheHighlightedInstantRowBeforeSpotlightAnswers() async {
        await inEnglish {
            let first = Field()
            first.type("sl")
            first.press(FakeHost.enter)
            #expect(first.host.opened == [Self.slack.path], "\(first.host.opened)")
            let picked = Field()
            picked.type("s")
            picked.press(FakeHost.down)
            picked.press(FakeHost.enter)
            #expect(picked.host.opened == [Self.slack.path], "\(picked.host.opened)")
        }
    }

    @Test func onlyContentMatchesAreStillListedToPickFrom() async {
        await inEnglish {
            let notes = SearchResult(name: "notes.md", path: "/Users/me/notes.md", matchedContent: true)
            let todo = SearchResult(name: "todo.txt", path: "/Users/me/todo.txt", matchedContent: true)
            let listed = Field()
            listed.type("xy")
            #expect(listed.answer("xy", with: [notes, todo]), "\(listed.rows)")
            listed.press(FakeHost.enter)
            #expect(listed.host.opened.isEmpty, "\(listed.host.opened)")
            #expect(listed.waitForSearch("xy") && listed.spotlight.asked == ["xy", "xy"], "\(listed.spotlight.asked)")
            listed.spotlight.answer("xy", with: [notes, todo])
            #expect(listed.host.settle { listed.host.composer.phase == .choosing }, "\(listed.host.composer.phase)")
            #expect(["notes.md", "todo.txt"].allSatisfy(listed.rows.contains), "\(listed.rows)")
            let picked = Field()
            picked.type("xy")
            #expect(picked.answer("xy", with: [notes, todo]), "\(picked.rows)")
            picked.press(FakeHost.down)
            picked.press(FakeHost.enter)
            #expect(picked.host.opened == [todo.path], "\(picked.host.opened)")
        }
    }
}
