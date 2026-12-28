import Foundation

extension EnglishWordsEngine {
    func changing(arrow: Bool = false, _ change: () -> Bool) -> Bool {
        let hides = !removed.isEmpty || lettersPlaced?.place != nil
        let page = hides ? base.snapshot().pageNumber : 0
        let done = change()
        if hides || lettersAsTyped?(base.rawInput)?.removed == true { skipEmptyPages(from: page, arrow: arrow) }
        return done
    }

    public func candidatePage(_ number: Int) -> EngineSnapshot? {
        guard var page = base.candidatePage(number) else { return nil }
        let entries = layout(page, raw: base.rawInput)
        page.highlighted = 0
        guard !Self.isLibrimes(entries, of: page) else { return page }
        page.candidates = numbered(entries, of: page)
        return page
    }

    func numbered(_ entries: [Entry], of snap: EngineSnapshot) -> [EngineCandidate] {
        entries.enumerated().map { place, entry in
            let label = place < 10 ? String((place + 1) % 10) : ""
            switch entry {
            case let .base(i):
                return EngineCandidate(label: label, text: snap.candidates[i].text, comment: snap.candidates[i].comment)
            case let .word(word): return EngineCandidate(label: label, text: word)
            }
        }
    }
}
