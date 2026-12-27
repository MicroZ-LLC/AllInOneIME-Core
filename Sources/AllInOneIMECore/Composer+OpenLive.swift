import Foundation

extension Composer {
    public var liveQuery: String? {
        guard !isLevelTwo, voice == .off, !engineState.isComposing, draftCommand == .open else { return nil }
        let query = sentText
        return query.isEmpty ? nil : query
    }

    public var currentLiveResults: [SearchResult] {
        guard let query = liveQuery else { return [] }
        if live.query != query {
            let keywords = FileSearchRanking.keywords(in: query)
            live.show(
                query, instant: live.knows(query) ? [] : folderFirst(instantResults(query), for: query),
                fits: { Self.stillMatches($0, keywords, for: query) })
            if let completed = completedFolder, completed.query == query, live.rows.first?.path != completed.folder.path {
                live.list(folderFirst(live.rows, for: query))
            }
        }
        return live.rows
    }

    public var opensLiveResult: Bool {
        let live = currentLiveResults
        return live.indices.contains(liveHighlight) && (self.live.highlightMoved || !live.allSatisfy(\.matchedContent))
    }

    public func receiveLive(_ results: [SearchResult], for query: String, isFinal: Bool = true) -> [Effect] {
        let current = liveQuery
        if let current, query != current { _ = currentLiveResults }
        let keywords = FileSearchRanking.keywords(in: current ?? "")
        let changed = live.receive(
            results, for: query, current: current, isFinal: isFinal,
            fits: { Self.stillMatches($0, keywords, for: current ?? "") })
        if query == current, completedFolder?.query == query { live.list(folderFirst(live.rows, for: query)) }
        return changed ? [.showPanel] : []
    }

    public func forgetRecentLive() {
        live.clear(everything: true)
        oneAtFiles.clear(everything: true)
        lists.clear(everything: true)
        completedFolder = nil
    }

    func folderFirst(_ rows: [SearchResult], for query: String) -> [SearchResult] {
        guard let completed = completedFolder, completed.query == query else { return rows }
        return [completed.folder] + rows.filter { $0.path != completed.folder.path }
    }

    static func stillMatches(_ result: SearchResult, _ keywords: [String], for text: String = "") -> Bool {
        guard !keywords.isEmpty, !text.hasPrefix("/"), !text.hasPrefix("~") else { return false }
        return FileSearchRanking.matches(result.path, names: [result.name] + (result.chineseName.map { [$0] } ?? []), keywords: keywords)
    }

    func opening(_ path: String) -> Effect {
        completedFolder = nil
        live.clear(everything: true)
        oneAtFiles.clear(everything: true)
        return .open(path: path)
    }

    func completeLivePath() -> [Effect] {
        let rows = currentLiveResults
        guard rows.indices.contains(liveHighlight) else { return [] }
        let result = rows[liveHighlight]
        draft = commandTrigger + "open " + Self.abbreviatingHome(result.path) + (result.isFolder ? "/" : "")
        completedFolder = result.isFolder ? liveQuery.map { ($0, result) } : nil
        live.clear()
        return [.updateMarkedText, .showPanel]
    }
}
