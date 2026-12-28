import Foundation

public struct CandidateRows: Equatable, Sendable {
    public static let shown = 5
    public var pages: [EngineSnapshot]
    public var current: Int
}

struct CandidateRowsState {
    struct Open {
        var first: Int
        let pinyin: String
    }

    var horizontal = false
    var open: Open?
}

extension Composer {
    public var horizontalCandidates: Bool {
        get { rowsState.horizontal }
        set {
            rowsState.horizontal = newValue
            if !newValue { rowsState.open = nil }
        }
    }

    public var candidateRows: CandidateRows? {
        guard candidatesExpanded, let engine, let first = rowsState.open?.first else { return nil }
        var pages = filledPages(from: first, engine)
        guard let current = pages.firstIndex(where: { $0.pageNumber == engineState.pageNumber }) else { return nil }
        pages[current] = engineState
        return CandidateRows(pages: pages, current: current)
    }

    public var candidatesExpanded: Bool {
        guard let open = rowsState.open, let engine = rowsEngine else { return false }
        return open.pinyin == pinyinOfRows(engine)
    }

    var opensCandidateRows: Bool {
        !candidatesExpanded && rowsEngine != nil && engineState.pageNumber == 0 && !engineState.isLastPage
    }

    private var rowsEngine: PinyinEngine? {
        guard horizontalCandidates, !isLevelTwo, oneAt == nil || oneAtTypesWords, voice == .off, engineState.isComposing,
            let engine, engine.language == .chinese
        else { return nil }
        return engine
    }

    private func pinyinOfRows(_ engine: PinyinEngine) -> String {
        let picked = String(engineState.preedit.unicodeScalars.filter { $0.properties.isIdeographic })
        return "\(engine.rawInput)\u{0}\(picked)\u{0}\(engineState.caretInside)"
    }

    private func filledPage(after number: Int, step: Int = 1, _ engine: PinyinEngine) -> EngineSnapshot? {
        var next = number + step
        while let page = engine.candidatePage(next) {
            if !page.candidates.isEmpty { return page }
            next += step
        }
        return nil
    }

    private func filledPages(from first: Int, _ engine: PinyinEngine) -> [EngineSnapshot] {
        var pages: [EngineSnapshot] = []
        var number = first - 1
        while pages.count < CandidateRows.shown, let page = filledPage(after: number, engine) {
            pages.append(page)
            number = page.pageNumber
        }
        return pages
    }

    func followCandidateRows() {
        guard let open = rowsState.open else { return }
        guard let engine = rowsEngine, open.pinyin == pinyinOfRows(engine) else {
            rowsState.open = nil
            return
        }
        let page = engineState.pageNumber
        if page < open.first {
            rowsState.open?.first = page
        } else if !filledPages(from: open.first, engine).contains(where: { $0.pageNumber == page }) {
            var top = page
            for _ in 1..<CandidateRows.shown {
                guard let above = filledPage(after: top, step: -1, engine) else { break }
                top = above.pageNumber
            }
            rowsState.open?.first = top
        }
    }

    func candidateRowsKey(_ key: Key, _ engine: PinyinEngine) -> CandidateKey? {
        let expanded = candidatesExpanded
        switch key {
        case .escape where expanded:
            rowsState.open = nil
            return .done([.updateMarkedText, .showPanel])
        case .arrow(.up) where expanded:
            return .done(moveRow(by: -1, engine))
        case .arrow(.down) where expanded:
            return .done(moveRow(by: 1, engine))
        case .arrow(.down):
            guard rowsEngine != nil, filledPage(after: engineState.pageNumber, engine) != nil else { return nil }
            rowsState.open = .init(first: engineState.pageNumber, pinyin: pinyinOfRows(engine))
            return .done(moveRow(by: 1, engine))
        default:
            return nil
        }
    }

    private func moveRow(by step: Int, _ engine: PinyinEngine) -> [Effect] {
        guard let target = filledPage(after: engineState.pageNumber, step: step, engine) else { return [] }
        turn(engine, toPage: target.pageNumber)
        return afterEngineChange(engine, effects: [])
    }

    private func turn(_ engine: PinyinEngine, toPage target: Int) {
        var page = engine.snapshot().pageNumber
        while page != target {
            _ = engine.processKey(page < target ? RimeKey.pageDown : RimeKey.pageUp, mask: 0)
            let now = engine.snapshot().pageNumber
            if now == page { return }
            page = now
        }
    }

    func standOnRow(of choice: Int) -> Int {
        guard let rows = candidateRows, let engine else { return choice }
        var start = 0
        for page in rows.pages {
            if choice < start + page.candidates.count {
                turn(engine, toPage: page.pageNumber)
                engineState = engine.snapshot()
                return choice - start
            }
            start += page.candidates.count
        }
        return choice
    }
}
