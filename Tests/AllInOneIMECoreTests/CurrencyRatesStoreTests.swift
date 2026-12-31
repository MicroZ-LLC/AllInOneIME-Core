import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct CurrencyRatesStoreTests {
    static let day = Date(timeIntervalSince1970: 1_798_000_000)

    final class Source: Sendable {
        let state = Locked(initialState: (now: day, downloads: 0, fails: false))

        func store(_ file: URL?) -> CurrencyRatesStore {
            CurrencyRatesStore(file: file, now: { self.state.withLock { $0.now } }, download: {
                try self.state.withLock { state in
                    state.downloads += 1
                    if state.fails { throw URLError(.timedOut) }
                    return CurrencyRates(perDollar: ["USD": 1, "CNY": Double(6 + state.downloads)], fetchedAt: state.now)
                }
            })
        }

        func pass(hours: Double) { state.withLock { $0.now += hours * 3600 } }
        var now: Date { state.withLock { $0.now } }
        var downloads: Int { state.withLock { $0.downloads } }
    }

    static func arrives(_ store: CurrencyRatesStore) async throws {
        let came = Locked(initialState: false)
        store.wanted { came.withLock { $0 = true } }
        try #require(await Timing.eventually { came.withLock { $0 } }, "the rates never came")
        try await ends(store)
    }

    static func ends(_ store: CurrencyRatesStore) async throws {
        try #require(await Timing.eventually { !store.isAtWork }, "the store never ended its work")
    }

    @Test func aFreshFileIsReadAndNothingIsDownloaded() async throws {
        let file = TestScratch.temporary("rates-\(UUID().uuidString)/rates.json"), first = Source()
        let kept = first.store(file)
        try await Self.arrives(kept)
        #expect(first.downloads == 1 && kept.current(now: Self.day)?.perDollar["CNY"] == 7)
        let later = Source()
        later.pass(hours: 20)
        let read = later.store(file)
        #expect(read.current(now: later.now) == nil, "the file isn't read before an amount is typed")
        try await Self.arrives(read)
        #expect(later.downloads == 0 && read.current(now: later.now)?.perDollar["CNY"] == 7)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test func anOldFileStandsInWhenTheDownloadFails() async throws {
        let file = TestScratch.temporary("rates-\(UUID().uuidString)/rates.json")
        try await Self.arrives(Source().store(file))
        let later = Source()
        later.state.withLock { $0.fails = true }
        later.pass(hours: 72)
        let store = later.store(file)
        try await Self.arrives(store)
        #expect(later.downloads == 1 && store.current(now: later.now)?.perDollar["CNY"] == 7)
        for _ in 1...3 { store.wanted {} }
        #expect(later.downloads == 1, "not again within the hour")
        later.state.withLock { $0.fails = false }
        later.pass(hours: 1.1)
        try await Self.arrives(store)
        #expect(later.downloads == 2 && store.current(now: later.now)?.perDollar["CNY"] == 8)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test(arguments: [true, false]) func aFailureCountsAfterARestartToo(hasOldRates: Bool) async throws {
        let file = TestScratch.temporary("rates-\(UUID().uuidString)/rates.json"), source = Source()
        if hasOldRates { try await Self.arrives(source.store(file)) }
        source.state.withLock { ($0.downloads, $0.fails) = (0, true) }
        source.pass(hours: 48)
        let first = source.store(file)
        first.wanted {}
        try await Self.ends(first)
        #expect(Self.heldUntil(file) == source.now.addingTimeInterval(3600))
        let restarted = source.store(file)
        restarted.wanted {}
        try await Self.ends(restarted)
        #expect(source.downloads == 1, "not again within the hour")
        #expect((restarted.current(now: source.now) != nil) == hasOldRates)
        source.state.withLock { $0.fails = false }
        source.pass(hours: 1.1)
        try await Self.arrives(source.store(file))
        #expect(source.downloads == 2)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    @Test(arguments: [(-1.0, false), (0.0, true), (168.0, true), (169.0, false)]) func ratesAreUsedForAWeek(hours: Double, used: Bool) {
        let rates = CurrencyRates(perDollar: ["USD": 1], fetchedAt: Self.day)
        #expect(rates.isCurrent(at: Self.day.addingTimeInterval(hours * 3600)) == used)
    }

    static func heldUntil(_ file: URL) -> Date? {
        let kept = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return (kept?["heldUntil"] as? Double).map(Date.init(timeIntervalSinceReferenceDate:))
    }

    @Test func ratesThatCouldNotBeKeptAreNotDownloadedAgainTheSameDay() async throws {
        let folder = TestScratch.temporary("rates-\(UUID().uuidString)"), file = folder.appendingPathComponent("rates.json")
        let aside = folder.appendingPathExtension("aside"), source = Source()
        let first = CurrencyRatesStore(file: file, now: { source.now }, download: {
            try FileManager.default.moveItem(at: folder, to: aside)
            try Data().write(to: folder)
            return CurrencyRates(perDollar: ["USD": 1], fetchedAt: source.now)
        })
        try await Self.arrives(first)
        #expect(first.current(now: source.now) != nil)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: aside, to: folder)
        source.pass(hours: 23)
        let sameDay = source.store(file)
        sameDay.wanted {}
        try await Self.ends(sameDay)
        #expect(source.downloads == 0)
        source.pass(hours: 1.1)
        try await Self.arrives(source.store(file))
        #expect(source.downloads == 1)
        try FileManager.default.removeItem(at: folder)
    }

    @Test func nothingIsDownloadedWhereItCannotBeKept() async throws {
        let notAFolder = TestScratch.temporary("rates-\(UUID().uuidString)"), source = Source()
        try Data().write(to: notAFolder)
        for _ in 1...2 {
            let store = source.store(notAFolder.appendingPathComponent("rates.json"))
            store.wanted {}
            try await Self.ends(store)
        }
        #expect(source.downloads == 0)
        try FileManager.default.removeItem(at: notAFolder)
    }

    @Test func everyoneWhoWaitsHearsOfOneDownload() async {
        let (opened, gate) = AsyncStream.makeStream(of: Void.self), downloads = Locked(initialState: 0)
        let store = CurrencyRatesStore(file: nil, now: { Self.day }, download: {
            downloads.withLock { $0 += 1 }
            for await _ in opened { break }
            return CurrencyRates(perDollar: ["USD": 1], fetchedAt: Self.day)
        })
        await confirmation(expectedCount: 3) { heard in
            await withTaskGroup(of: Void.self) { group in
                for _ in 1...3 {
                    await withCheckedContinuation { asked in
                        group.addTask {
                            await withCheckedContinuation { done in
                                store.wanted { done.resume() }
                                asked.resume()
                            }
                            heard()
                        }
                    }
                }
                gate.yield()
            }
        }
        #expect(downloads.withLock { $0 } == 1)
    }

    @Test func theSourcesAnswerIsRead() throws {
        let url = try #require(Bundle.module.url(forResource: "er-api-USD", withExtension: "json", subdirectory: "Fixtures/xe"))
        let rates = try CurrencyRatesStore.read(Data(contentsOf: url), fetchedAt: Self.day)
        #expect(rates.perDollar.count > 100 && rates.convert(1, from: "USD", to: "CNY") == rates.perDollar["CNY"])
        #expect(throws: (any Error).self) {
            try CurrencyRatesStore.read(Data(#"{"result":"error","rates":{}}"#.utf8), fetchedAt: Self.day)
        }
    }
}
