import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class CurrencyRatesStore: Sendable {
    static let retryAfter: TimeInterval = 3600
    static let source = "https://open.er-api.com/v6/latest/USD"

    private struct State {
        var rates: CurrencyRates?
        var fileRead = false
        var fetching = false
        var waiting: [@Sendable () -> Void] = []
        var failedAt: Date?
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

    func wanted(arrived: @escaping @Sendable () -> Void) {
        let now = now()
        let starts = state.withLock { state in
            let isFresh = state.rates?.isFresh(at: now) == true
            let failedJustNow = state.failedAt.map { (0..<Self.retryAfter).contains(now.timeIntervalSince($0)) } ?? false
            guard state.fetching || !isFresh && !failedJustNow else { return false }
            state.waiting.append(arrived)
            defer { state.fetching = true }
            return !state.fetching
        }
        guard starts else { return }
        Task.detached(priority: .utility) { [self] in
            let arrives = await fetch()
            let waiting = state.withLock { state in
                defer { (state.waiting, state.fetching) = ([], false) }
                return state.waiting
            }
            if arrives { waiting.forEach { $0() } }
        }
    }

    private func fetch() async -> Bool {
        if !state.withLock({ $0.fileRead }) {
            let kept = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(CurrencyRates.self, from: $0) }
            let isFresh = kept?.isFresh(at: now()) == true
            state.withLock { ($0.rates, $0.fileRead) = (kept, true) }
            if isFresh { return true }
        }
        do {
            let rates = try await download()
            state.withLock { ($0.rates, $0.failedAt) = (rates, nil) }
            keep(rates)
            return true
        } catch {
            let failedAt = now()
            state.withLock { $0.failedAt = failedAt }
            return current(now: failedAt) != nil
        }
    }

    private func keep(_ rates: CurrencyRates) {
        guard let file, let data = try? JSONEncoder().encode(rates) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Platform.current.files.writePrivate(data, to: file)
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
