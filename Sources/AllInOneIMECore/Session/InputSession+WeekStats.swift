import Foundation

struct WeekStatsRuns {
    struct Run {
        var id: String
        var source: WeekStats.CommandSource
        var app: String?
        var ai: Bool
        var era: Int
    }

    var pending: [Int: [Run]] = [:]
    static let limit = 16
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
        guard name != Command.stats.name, !name.hasPrefix("insert:"), !nothingLeavesDevice() else { return }
        let command = composer.commands.first { $0.name == name } ?? ([Command.edit] + Command.builtins).first { $0.name == name }
        let run = WeekStatsRuns.Run(id: name, source: command.map(WeekStats.CommandSource.init) ?? .own, app: app,
                                    ai: command.map { $0.kind == .convert || $0.kind == .generate } ?? false,
                                    era: services.weekStats.era)
        guard let request = effects.lazy.compactMap(\.startedRequest).first else {
            record(run, fromCache: false)
            return
        }
        weekStatsRuns.pending[request, default: []].append(run)
        if weekStatsRuns.pending.count > WeekStatsRuns.limit, let oldest = weekStatsRuns.pending.keys.min() {
            weekStatsRuns.pending[oldest] = nil
        }
    }

    func runAnswered(_ request: Int, fromCache: Bool) {
        guard let runs = weekStatsRuns.pending.removeValue(forKey: request), !nothingLeavesDevice() else { return }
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
            return Command.catalog(config.customCommands, plugins: services.plugins(false),
                                   scripts: index.enabled(config.disabledExtensions),
                                   snippets: index.enabledSnippets(config.disabledExtensions), absent: config.absentAddons)
                .contains { $0.name == run.id && WeekStats.CommandSource($0) == .plugin }
        }
    }

    func runFailed(_ request: Int) {
        weekStatsRuns.pending[request] = nil
    }

    private func record(_ run: WeekStatsRuns.Run, fromCache: Bool) {
        services.weekStats.recordCommand(id: run.id, source: run.source, bundleID: run.app, usedAI: run.ai && !fromCache,
                                         era: run.era)
    }

    func countClipboardPaste() {
        guard !nothingLeavesDevice() else { return }
        services.weekStats.recordClipboardPaste()
    }

    public func weekStatsImageCopied(_ copied: Bool) -> [SessionOutput] {
        let words = WeekStatsWords(language: composer.messages.language)
        return showNotice(copied ? words.imageCopied : words.imageNotCopied)
    }

    func countTyped(_ text: String) {
        guard !nothingLeavesDevice() else { return }
        services.weekStats.recordTypedCharacters(Self.typedCharacters(in: text))
    }

    static func typedCharacters(in text: String) -> Int {
        text.reduce(0) { $1.isWhitespace || $1.isNewline ? $0 : $0 + 1 }
    }
}
