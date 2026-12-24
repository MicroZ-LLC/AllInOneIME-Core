import Foundation

extension Autocomplete {
    public enum Reason: Equatable, Sendable, CaseIterable {
        case noFasterAI
        case signIn
        case turnOnAgain
        case usedUp
    }

    public struct CloudState: Equatable, Sendable {
        public var signedOut: Bool
        public var usedUp: Bool

        public init(signedOut: Bool = false, usedUp: Bool = false) {
            self.signedOut = signedOut
            self.usedUp = usedUp
        }
    }

    public struct SwitchState: Equatable, Sendable {
        public var on: Bool
        public var available: Bool
        public var reason: Reason?

        public init(on: Bool, available: Bool, reason: Reason?) {
            self.on = on
            self.available = available
            self.reason = reason
        }
    }

    public static func switchState(_ config: Config, asks: Config?, signedIn: Bool, cloud: CloudState = CloudState()) -> SwitchState {
        guard let asks else { return SwitchState(on: false, available: false, reason: .noFasterAI) }
        guard asks.provider == .hosted else { return SwitchState(on: config.autocomplete, available: true, reason: nil) }
        guard signedIn, !cloud.signedOut else { return SwitchState(on: false, available: true, reason: .signIn) }
        guard config.autocomplete else { return SwitchState(on: false, available: true, reason: nil) }
        guard config.cloudAutocompleteAllowed else { return SwitchState(on: false, available: true, reason: .turnOnAgain) }
        return SwitchState(on: true, available: true, reason: cloud.usedUp ? .usedUp : nil)
    }

    struct CloudGate {
        static let trouble: TimeInterval = 60
        static let day: TimeInterval = 24 * 3600

        private var signedOut = false
        private var usedUpOn: Int?
        private var troubleUntil: TimeInterval?

        func state(at now: Date) -> CloudState { CloudState(signedOut: signedOut, usedUp: usedUpOn == Self.dayUTC(now)) }

        func isOpen(at now: Date, uptime: TimeInterval) -> Bool {
            state(at: now) == CloudState() && troubleUntil.map { uptime >= $0 } ?? true
        }

        mutating func failed(_ error: any Error, at now: Date, uptime: TimeInterval) {
            switch error {
            case ProviderError.signedOut: signedOut = true
            case ProviderError.quotaExhausted: usedUpOn = Self.dayUTC(now)
            case is CancellationError: break
            case let error as URLError where error.code == .cancelled: break
            default: troubleUntil = uptime + Self.trouble
            }
        }

        private static func dayUTC(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / day).rounded(.down)) }
    }
}

extension AutocompleteStore {
    public func cloudState() -> Autocomplete.CloudState {
        cloudGate.withLock { $0.state(at: Platform.current.clock.now) }
    }

    public func cloudAccountChanged() {
        cloudGate.withLock { $0 = Autocomplete.CloudGate() }
    }

    func cloudIsOpen(uptime: TimeInterval) -> Bool {
        cloudGate.withLock { $0.isOpen(at: Platform.current.clock.now, uptime: uptime) }
    }

    func cloudFailed(_ error: any Error, uptime: TimeInterval) {
        cloudGate.withLock { $0.failed(error, at: Platform.current.clock.now, uptime: uptime) }
    }
}

extension Converter {
    public func autocompleteConfig(_ config: Config, readingKeys: Bool = true, asksOnDevice: Bool = true) -> Config? {
        config.provider == .hosted ? config : fastConfig(config, readingKeys: readingKeys, asksOnDevice: asksOnDevice)
    }

    func autocompleteSettings(app: String?) throws -> FastRoute {
        let config = try Self.settings(try loadConfig(), app: app)
        guard let asks = autocompleteConfig(config) else { return FastRoute(config: config, slow: true) }
        guard asks.provider != .hosted || asks.cloudAutocompleteAllowed else { throw CancellationError() }
        return FastRoute(config: asks)
    }

    func autocompleteRoute(app: String?) -> Autocomplete.Route? {
        guard let config = try? Self.settings(loadConfig(), app: app), let asks = autocompleteConfig(config),
              asks.provider != .hosted || isReady(.hosted, config: asks) else { return nil }
        return Autocomplete.route(asks)
    }
}
