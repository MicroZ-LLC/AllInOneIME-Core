import Foundation

public struct WeekStatsRuns: Sendable {
    public struct Run: Equatable, Sendable {
        public var id: String
        public var source: WeekStats.CommandSource
        public var app: String?
        public var ai: Bool
        public var era: Int

        public init(id: String, source: WeekStats.CommandSource, app: String?, ai: Bool, era: Int) {
            (self.id, self.source, self.app, self.ai, self.era) = (id, source, app, ai, era)
        }
    }

    var pending: [Int: [Run]] = [:]
    static let limit = 16

    public init() {}

    public mutating func start(_ run: Run, among effects: [Composer.Effect]) -> Run? {
        guard let request = effects.lazy.compactMap(\.startedRequest).first else { return run }
        pending[request, default: []].append(run)
        if pending.count > Self.limit, let oldest = pending.keys.min() { pending[oldest] = nil }
        return nil
    }

    public mutating func answered(_ request: Int) -> [Run] { pending.removeValue(forKey: request) ?? [] }

    public mutating func failed(_ request: Int) { pending[request] = nil }

    public static func characters(in text: String) -> Int {
        text.reduce(0) { $1.isWhitespace || $1.isNewline ? $0 : $0 + 1 }
    }
}

extension Composer.Effect {
    var startedRequest: Int? {
        switch self {
        case let .startConversion(_, id), let .startCommand(_, _, id), let .search(_, id), let .startRun(_, _, id),
            let .startScript(_, _, _, id, _), let .startPlan(_, _, id), let .reask(_, _, id), let .listAgents(id):
            return id
        default:
            return nil
        }
    }
}

extension InputSession {
    func countRun(_ name: String, in effects: [Composer.Effect]) {
        guard name != Command.stats.name, !name.hasPrefix("insert:"), !countsNothing else { return }
        let command = composer.commands.first { $0.name == name } ?? ([Command.edit] + Command.builtins).first { $0.name == name }
        let run = WeekStatsRuns.Run(
            id: name, source: command.map(WeekStats.CommandSource.init) ?? .own, app: app,
            ai: command.map { $0.kind == .convert || $0.kind == .generate } ?? false,
            era: services.weekStats.era)
        if let now = weekStatsRuns.start(run, among: effects) { record(now, fromCache: false) }
    }

    func runAnswered(_ request: Int, fromCache: Bool) {
        let runs = weekStatsRuns.answered(request)
        guard !countsNothing else { return }
        for run in runs where stillThere(run) { record(run, fromCache: fromCache) }
    }

    private func stillThere(_ run: WeekStatsRuns.Run) -> Bool {
        let config = services.loadSettings()
        switch run.source {
        case .builtIn:
            return true
        case .own:
            return WeekStats.ownCommandNames(config).contains(run.id)
        case .plugin:
            let index = services.loadExtensions(config, false)
            return Command.catalog(
                config.customCommands, plugins: services.plugins(false),
                scripts: index.enabled(config.disabledExtensions),
                snippets: index.enabledSnippets(config.disabledExtensions), absent: config.absentAddons
            )
            .contains { $0.name == run.id && WeekStats.CommandSource($0) == .plugin }
        }
    }

    func runFailed(_ request: Int) {
        weekStatsRuns.failed(request)
    }

    private func record(_ run: WeekStatsRuns.Run, fromCache: Bool) {
        services.weekStats.recordCommand(
            id: run.id, source: run.source, bundleID: run.app, usedAI: run.ai && !fromCache,
            era: run.era)
    }

    func countClipboardPaste() {
        guard !countsNothing else { return }
        services.weekStats.recordClipboardPaste()
    }

    public func weekStatsImageCopied(_ copied: Bool) -> [SessionOutput] {
        let words = WeekStatsWords(language: composer.messages.language)
        return showNotice(copied ? words.imageCopied : words.imageNotCopied)
    }

    private var countsNothing: Bool { nothingLeavesDevice() || currentField.keepsNothing }

    func countTyped(_ text: String) {
        guard !countsNothing else { return }
        services.weekStats.recordTypedCharacters(WeekStatsRuns.characters(in: text))
    }
}
