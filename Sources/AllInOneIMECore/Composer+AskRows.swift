import Foundation

extension Composer {
    struct FrontAhead {
        var pause: (id: Int, text: String)?
        var reading: (id: Int, text: String, app: String?)?
        var read: AheadRead?
        var unreadable = false
        var empty = false
        var done = false
        var keyOnDimmed = false
        var paused: String?
        var pointed: (text: String, final: Bool, points: Bool)?
        var gate: (key: AheadGate, asks: Bool)?
        var choice: (id: String, draft: String)?
        var picked: HeldDraft?
        var keyRow: OneAt.Action?
        var shown: ShownRows?
    }

    struct ShownRows: Equatable {
        var rows: [OneAt.Action] = []
        var first = 0
        var highlighted: Int?
    }

    struct AheadRead {
        var id: Int
        var context: FrontContext
        var text: String
        var app: String?
        var at: Date
    }

    struct AheadGate: Equatable {
        var text: String
        var letters: String?
        var question: Bool
        var context: Bool
        var generation: Int
        var app: String?
        var on: Bool
    }

    var askText: String {
        if let typed = oneAt?.text { return typed.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard draftCommand == .question else { return "" }
        let state = engineState
        guard state.isComposing, state.candidates.indices.contains(state.highlighted) else { return frontRequest }
        return (frontRequest + state.candidates[state.highlighted].text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var readsWindow: () -> Bool {
        get { replyState.readsWindow }
        set { replyState.readsWindow = newValue }
    }

    var asksAhead: Bool {
        let key = aheadGate
        if let gate = replyState.ahead.gate, gate.key == key { return gate.asks }
        return asksAheadNow
    }

    var asksAheadNow: Bool {
        let key = aheadGate
        let asks =
            key.on && key.context && aheadTextMayTakeWindow(key)
            && aiAllowed() && !secureInputActive() && readsFrontContext() && readsWindow()
        replyState.ahead.gate = (key, asks)
        return asks
    }

    private var aheadGate: AheadGate {
        let question = oneAt == nil && draftCommand == .question
        let context = !isLevelTwo && voice == .off && selection == nil && !selectionMayCome && attachment == nil
        return AheadGate(
            text: askText, letters: oneAt?.letters, question: question, context: context,
            generation: commandsGeneration, app: appInUse(), on: Features.frontContext)
    }

    private func aheadTextMayTakeWindow(_ key: AheadGate) -> Bool {
        guard oneAt != nil || key.question, !key.text.isEmpty, !Self.isOneLatinToken(key.text) else { return false }
        return key.letters.map { matches(for: $0).isEmpty } ?? true
    }

    public func aheadGateChanged() -> [Effect] {
        let before = replyState.ahead.gate?.asks
        replyState.ahead.gate = nil
        guard !isLevelTwo, voice == .off, oneAt != nil || draftCommand == .question, asksAheadNow != before else { return [] }
        return forField([.showPanel])
    }

    static func isOneLatinToken(_ text: String) -> Bool {
        !text.contains(where: \.isWhitespace) && text.unicodeScalars.allSatisfy { !$0.properties.isAlphabetic || isLatin($0) }
    }

    private static func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x41...0x5A, 0x61...0x7A, 0xAA, 0xBA, 0xC0...0x24F, 0x1E00...0x1EFF, 0x2C60...0x2C7F, 0xA720...0xA7FF,
            0xFF21...0xFF3A, 0xFF41...0xFF5A:
            return true
        default: return false
        }
    }

    public var offersAhead: Bool { !replyState.ahead.done && asksAhead }

    public var aheadUnreadable: Bool { replyState.ahead.unreadable && offersAhead }

    var aheadUnavailable: OneAt.Unavailable? {
        guard aheadUnreadable else { return nil }
        return replyState.ahead.empty ? .frontEmpty : .frontUnreadable
    }

    public var aheadSaysUnreadable: Bool { aheadUnreadable && (replyState.ahead.keyOnDimmed || aheadPointed) }

    var aheadPointed: Bool {
        let text = askText, final = replyState.ahead.paused == text
        guard !text.isEmpty else { return false }
        if let known = replyState.ahead.pointed, known.text == text, known.final == final { return known.points }
        let points = FrontPointer.points(at: text, final: final)
        replyState.ahead.pointed = (text, final, points)
        return points
    }

    public var aheadContext: FrontContext? {
        guard replyState.ahead.picked == nil, replyState.ahead.reading == nil, aheadFresh else { return nil }
        return replyState.ahead.read?.context
    }

    public static let aheadFor: TimeInterval = 10

    var aheadFresh: Bool {
        guard let read = replyState.ahead.read else { return false }
        return read.app == appInUse() && now().timeIntervalSince(read.at) < Self.aheadFor
    }

    func aheadEffects() -> [Effect] {
        if let picked = replyState.ahead.picked, picked != aheadDraft { replyState.ahead.picked = nil }
        guard asksAhead, oneAt == nil || oneAtRows.contains(.askFront) else {
            replyState.ahead.pause = nil
            return []
        }
        let ahead = replyState.ahead, text = askText
        guard !ahead.unreadable, !ahead.done, ahead.read?.text != text, ahead.reading?.text != text,
            ahead.pause?.text != text, ahead.paused != text
        else { return [] }
        replyState.counter += 1
        replyState.ahead.pause = (replyState.counter, text)
        return [.frontPause(id: replyState.counter)]
    }

    func aheadPaused(id: Int) -> [Effect]? {
        guard let pause = replyState.ahead.pause, pause.id == id else { return nil }
        replyState.ahead.pause = nil
        guard pause.text == askText, !replyState.ahead.done, !replyState.ahead.unreadable, asksAheadNow else { return [] }
        replyState.ahead.paused = pause.text
        guard replyState.ahead.reading == nil, !aheadFresh else { return forField([.showPanel]) }
        return forField([askAhead(), .showPanel])
    }

    private func askAhead() -> Effect {
        replyState.counter += 1
        replyState.ahead.reading = (replyState.counter, askText, appInUse())
        return .readFrontContext(id: replyState.counter)
    }

    func aheadRead(_ context: FrontContext?, id: Int) -> [Effect]? {
        guard let reading = replyState.ahead.reading, reading.id == id else { return nil }
        let picked = replyState.ahead.picked
        (replyState.ahead.reading, replyState.ahead.picked) = (nil, nil)
        guard let context, !context.isEmpty else {
            (replyState.ahead.unreadable, replyState.ahead.read, replyState.ahead.pause) = (true, nil, nil)
            replyState.ahead.empty = context != nil
            if picked != nil { replyState.ahead.keyOnDimmed = true }
            return forField([.showPanel])
        }
        replyState.ahead.read = AheadRead(id: id, context: context, text: reading.text, app: reading.app, at: now())
        guard let picked, picked == aheadDraft, !replyState.ahead.done, asksAheadNow else { return forField([.showPanel]) }
        guard aheadFresh else {
            replyState.ahead.picked = picked
            return forField([askAhead(), .showPanel])
        }
        return forField(sendAhead())
    }

    func aheadStale(id: Int) -> [Effect]? {
        guard replyState.ahead.read?.id == id else { return nil }
        replyState.ahead.read?.at = .distantPast
        return offersAhead ? [.showPanel] : []
    }

    func aheadFailed(id: Int) -> [Effect]? {
        aheadRead(nil, id: id)
    }

    public func dropAheadPending() {
        (replyState.ahead.pause, replyState.ahead.reading, replyState.ahead.picked) = (nil, nil, nil)
        replyState.ahead.gate = nil
        if replyState.ahead.read == nil { replyState.ahead.paused = nil }
    }

    func panelShown(_ presented: Bool) {
        guard presented else { return replyState.ahead.shown = ShownRows() }
        if oneAt != nil {
            let rows = oneAtRows
            let highlighted = rows.isEmpty ? nil : oneAtHighlighted
            replyState.ahead.shown = ShownRows(rows: rows, first: oneAtFirstVisible, highlighted: highlighted)
        } else {
            replyState.ahead.shown = ShownRows(rows: questionAskRows, highlighted: questionAskHighlighted)
        }
    }

    func keyedRow(_ row: OneAt.Action?) -> OneAt.Action? {
        guard let shown = replyState.ahead.shown else { return row }
        return asShown(row, at: shown.highlighted, in: shown.rows)
    }

    func clickedRow(_ row: OneAt.Action?, at index: Int) -> OneAt.Action? {
        guard let shown = replyState.ahead.shown else { return row }
        return asShown(row, at: shown.first + index, in: shown.rows)
    }

    private func asShown(_ row: OneAt.Action?, at place: Int?, in rows: [OneAt.Action]) -> OneAt.Action? {
        let shown = place.flatMap { rows.indices.contains($0) ? rows[$0] : nil }
        let expired = rows.contains(where: \.isLastResult) && !oneAtRows.contains(where: \.isLastResult)
        return row == .askFront || shown == .askFront || shown?.isLastResult == true || expired ? shown : row
    }

    private var aheadDraft: HeldDraft {
        let rows = oneAt == nil ? questionAskRows : oneAtRows
        let index = oneAt == nil ? questionAskHighlighted : oneAtHighlighted
        let row = index.flatMap { rows.indices.contains($0) ? rows[$0].id : nil }
        return HeldDraft(
            draft: draft, composing: engineState.isComposing ? engineState.preedit : "", oneAt: oneAt?.text, row: row,
            app: appInUse())
    }

    func pickAhead() -> [Effect] {
        guard !replyState.ahead.done, asksAheadNow else { return [] }
        guard !replyState.ahead.unreadable else {
            replyState.ahead.keyOnDimmed = true
            return [.showPanel]
        }
        if aheadFresh { return sendAhead() }
        replyState.ahead.picked = aheadDraft
        replyState.ahead.pause = nil
        return replyState.ahead.reading == nil ? [askAhead(), .showPanel] : [.showPanel]
    }

    private func sendAhead() -> [Effect] {
        guard let context = replyState.ahead.read?.context else { return [] }
        replyState.ahead.picked = nil
        attachment = .front(.ready(context))
        guard oneAt == nil else { return writeOneAt(.question) }
        setLevelOnePhase()
        return startAction().effects
    }

    func convertAndStart(_ engine: PinyinEngine) -> [Effect] {
        onShownRow {
            let effects = engine.snapshot().isComposing ? convertComposition(engine) : []
            setLevelOnePhase()
            return effects + startAction().effects
        }
    }

    func startOnShownRow() -> Response {
        onShownRow { startAction() }
    }

    func insertSpaceKeepingRow() {
        let chosen = replyState.ahead.choice.flatMap { $0.draft == draft ? $0.id : nil }
        insertIntoDraft(" ")
        if let chosen { replyState.ahead.choice = (chosen, draft) }
    }

    private func onShownRow<T>(_ body: () -> T) -> T {
        replyState.ahead.keyRow = keyedRow(questionAskHighlighted.map { questionAskRows[$0] })
        defer { replyState.ahead.keyRow = nil }
        return body()
    }

    func attachAheadIfChosen() {
        guard draftCommand == .question, replyState.ahead.keyRow == .askFront, !replyState.ahead.unreadable,
            asksAheadNow, aheadFresh, let context = replyState.ahead.read?.context
        else { return }
        replyState.ahead.picked = nil
        attachment = .front(.ready(context))
    }

    func waitForAhead() -> [Effect]? {
        guard draftCommand == .question, replyState.ahead.keyRow == .askFront, offersAhead else { return nil }
        return pickAhead()
    }

    public var questionAskRows: [OneAt.Action] {
        guard draftCommand == .question, !engineState.isComposing, offersAhead else { return [] }
        return OneAt.askRows(pointed: aheadPointed)
    }

    public var questionAskHighlighted: Int? {
        let rows = questionAskRows
        guard !rows.isEmpty, questionHighlight == nil else { return nil }
        guard let choice = replyState.ahead.choice, choice.draft == draft else { return 0 }
        return rows.firstIndex { $0.id == choice.id } ?? 0
    }

    func moveQuestionRows(up: Bool) -> [Effect]? {
        let rows = questionAskRows, found = questionMatches
        guard !rows.isEmpty else { return nil }
        replyState.ahead.picked = nil
        let count = rows.count + found.count
        let current = questionHighlight.map { rows.count + $0 } ?? questionAskHighlighted ?? 0
        let next = ((current + (up ? -1 : 1)) % count + count) % count
        if next < rows.count {
            (replyState.ahead.choice, questionPick) = ((rows[next].id, draft), nil)
        } else {
            (replyState.ahead.choice, questionPick) = (nil, (next - rows.count, draft))
        }
        return [.showPanel]
    }

    func chooseQuestionRow(_ index: Int) -> [Effect] {
        let rows = questionAskRows
        guard index >= rows.count else {
            guard let row = clickedRow(rows[index], at: index) else { return [.showPanel] }
            (replyState.ahead.choice, questionPick) = ((row.id, draft), nil)
            if let shown = replyState.ahead.shown { replyState.ahead.shown?.highlighted = shown.rows.firstIndex(of: row) }
            return actionKeyPressed() ?? []
        }
        return showSavedAnswer(at: index - rows.count)
    }

    func questionRowClicked(_ index: Int) -> [Effect] {
        let rows = questionAskRows
        guard rows.indices.contains(index), rows[index] == .askFront, aheadUnreadable else { return [] }
        return pickAhead()
    }
}

private extension OneAt.Action {
    var isLastResult: Bool {
        if case .lastResult = self { return true }
        return false
    }
}
