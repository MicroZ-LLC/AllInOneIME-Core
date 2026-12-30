import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class CurrencyRatesStore: Sendable {
    static let retryAfter: TimeInterval = 3600
    static let longestHold: TimeInterval = 24 * 3600
    static let source = "https://open.er-api.com/v6/latest/USD"

    private struct State {
        var rates: CurrencyRates?
        var fileRead = false
        var fetching = false
        var waiting: [@Sendable () -> Void] = []
        var heldUntil: Date?
        var mayDownload = false

        func needsDownload(at now: Date) -> Bool {
            let left = heldUntil?.timeIntervalSince(now) ?? 0
            return rates?.isFresh(at: now) != true && !(left > 0 && left <= longestHold)
        }
    }

    private struct Kept: Codable {
        var perDollar: [String: Double]
        var fetchedAt: Date
        var heldUntil: Date?

        var rates: CurrencyRates? { perDollar.isEmpty ? nil : CurrencyRates(perDollar: perDollar, fetchedAt: fetchedAt) }
    }

    private let state = Locked(initialState: State())
    private let file: URL?
    private let now: @Sendable () -> Date
    private let download: @Sendable () async throws -> CurrencyRates

    public init(
        file: URL?, now: @escaping @Sendable () -> Date = { Platform.current.clock.now },
        download: @escaping @Sendable () async throws -> CurrencyRates
    ) {
        self.file = file
        self.now = now
        self.download = download
    }

    public func current(now: Date) -> CurrencyRates? { state.withLock { $0.rates }.flatMap { $0.isCurrent(at: now) ? $0 : nil } }

    func mayArrive() -> Bool {
        let now = now()
        return current(now: now) == nil && state.withLock { $0.fetching || !$0.fileRead || $0.needsDownload(at: now) }
    }

    func wanted(mayDownload: Bool = true, arrived: @escaping @Sendable () -> Void) {
        let now = now()
        let starts = state.withLock { state in
            guard state.fetching || !state.fileRead || mayDownload && state.needsDownload(at: now) else { return false }
            state.waiting.append(arrived)
            state.mayDownload = state.mayDownload || mayDownload
            defer { state.fetching = true }
            return !state.fetching
        }
        guard starts else { return }
        Task.detached(priority: .utility) { [self] in
            readFile()
            while true {
                guard let waiting = finishOrGoOn() else {
                    await fetch()
                    continue
                }
                if current(now: self.now()) != nil { waiting.forEach { $0() } }
                return
            }
        }
    }

    private func finishOrGoOn() -> [@Sendable () -> Void]? {
        let now = now()
        return state.withLock { state in
            let goesOn = state.mayDownload && state.needsDownload(at: now)
            state.mayDownload = false
            guard !goesOn else { return nil }
            defer { (state.waiting, state.fetching) = ([], false) }
            return state.waiting
        }
    }

    private func readFile() {
        guard !state.withLock({ $0.fileRead }) else { return }
        let kept = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
        state.withLock { ($0.rates, $0.heldUntil, $0.fileRead) = (kept?.rates, kept?.heldUntil, true) }
    }

    private func fetch() async {
        let old = state.withLock { $0.rates }
        guard hold(old, for: Self.longestHold), let rates = try? await download() else {
            hold(old, for: Self.retryAfter)
            return
        }
        state.withLock { ($0.rates, $0.heldUntil) = (rates, nil) }
        keep(rates, heldUntil: nil)
    }

    @discardableResult
    private func hold(_ rates: CurrencyRates?, for time: TimeInterval) -> Bool {
        let until = now().addingTimeInterval(time)
        state.withLock { $0.heldUntil = until }
        return keep(rates, heldUntil: until)
    }

    @discardableResult
    private func keep(_ rates: CurrencyRates?, heldUntil: Date?) -> Bool {
        guard let file else { return true }
        let kept = Kept(perDollar: rates?.perDollar ?? [:], fetchedAt: rates?.fetchedAt ?? .distantPast, heldUntil: heldUntil)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Platform.current.files.writePrivate(JSONEncoder().encode(kept), to: file)
            return true
        } catch {
            return false
        }
    }
}

extension CurrencyRatesStore {
    private struct Answer: Decodable {
        var result: String
        var rates: [String: Double]
    }

    public static func fromExchangeRateAPI() async throws -> CurrencyRates {
        guard let url = URL(string: source) else { throw URLError(.badURL) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "AllInOneIME", "Accept-Language": "en"]
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try read(data, fetchedAt: Platform.current.clock.now)
    }

    static func read(_ data: Data, fetchedAt: Date) throws -> CurrencyRates {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard answer.result == "success", answer.rates["USD"] == 1 else { throw URLError(.cannotParseResponse) }
        return CurrencyRates(perDollar: answer.rates, fetchedAt: fetchedAt)
    }
}
