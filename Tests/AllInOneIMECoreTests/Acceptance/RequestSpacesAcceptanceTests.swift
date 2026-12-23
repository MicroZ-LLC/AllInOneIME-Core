import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

final class ChineseMarksEngine: PinyinEngine {
    static let marks: [Character: String] = [".": "。", ",": "，", "!": "！", "?": "？", "^": "……", "\\": "、"]
    let base = FakeEngine()
    private var marked: String?

    init() {
        for word in ["please", "check", "this", "omw"] { base.dictionary[word] = [word, "体会"] }
    }

    func selectSchema(_ id: String) -> Bool { true }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard !base.ascii, mask & RimeKey.releaseMask == 0, (0x21...0x7E).contains(keycode) else { return base.processKey(keycode, mask: mask) }
        let character = Character(Unicode.Scalar(UInt8(keycode)))
        if character.isUppercase {
            base.input.append(character)
            return true
        }
        guard let mark = Self.marks[character] else { return base.processKey(keycode, mask: mask) }
        let words = base.candidates()
        marked = (words.indices.contains(base.highlighted) ? words[base.highlighted] : "") + mark
        base.clearComposition()
        return true
    }

    func takeCommit() -> String? {
        let text = [base.takeCommit(), marked].compactMap { $0 }.joined()
        marked = nil
        return text.isEmpty ? nil : text
    }

    func snapshot() -> EngineSnapshot { base.snapshot() }
    func selectCandidate(onPage index: Int) -> Bool { base.selectCandidate(onPage: index) }
    func deleteCandidate(onPage index: Int) -> Bool { base.deleteCandidate(onPage: index) }
    func commitComposition() -> String? { base.commitComposition() }
    var rawInput: String { base.rawInput }
    func clearComposition() { base.clearComposition() }
    func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
}

struct RequestSpacesAcceptanceTests {
    typealias Letters = LettersBeingTypedKeepTheirSpaceAcceptanceTests

    enum Line: CaseIterable, Sendable {
        case sentence, question, followUp

        func open(_ text: String, scheme: PinyinScheme = .full) throws -> FakeHost {
            let engine = ChineseMarksEngine()
            switch self {
            case .sentence: return try Letters.request("@" + text, engine, scheme: scheme)
            case .question: return try Letters.question(text, engine, scheme: scheme)
            case .followUp:
                let host = try Letters.question("", engine, scheme: scheme)
                Letters.tapShift(host)
                host.type("what is rust")
                host.press(FakeHost.enter)
                try #require(host.settle { host.composer.canRefine && host.composer.chatRounds.first?.answer == "OK" })
                host.type(text)
                Letters.tapShift(host)
                try #require(host.composer.inputLanguage == .chinese && (host.composer.refineLine ?? "") == text, "\(host.composer.refineLine ?? "-")")
                return host
            }
        }

        func text(_ host: FakeHost) -> String {
            switch self {
            case .sentence: String(host.composer.draft.dropFirst())
            case .question: String(host.composer.draft.dropFirst("@question ".count))
            case .followUp: host.composer.refineLine ?? ""
            }
        }
    }

    enum Pick: CaseIterable, Sendable {
        case click, digit

        func pick(_ phrase: String, in host: FakeHost) throws {
            let words = host.composer.engineState.candidates.map(\.text)
            let place = try #require(words.firstIndex(of: phrase), "\(words)")
            if self == .digit { return _ = host.press(k(String(place + 1))) }
            try #require(host.panel?.rows.map(\.text) == words, "\(host.panel?.rows.map(\.text) ?? [])")
            host.send(.pick(place))
        }
    }

    static let phrase = "On my way!"
    static let picks: [(line: Line, pick: Pick)] = Line.allCases.map { ($0, .digit) } + [(.question, .click)]
    static let marks = ChineseMarksEngine.marks.map { (key: String($0.key), mark: $0.value) }.sorted { $0.key < $1.key }

    @Test(arguments: Line.allCases, marks)
    func aChineseMarkThatEndsTheLastWordKeepsItsSpace(line: Line, mark: (key: String, mark: String)) async throws {
        try await withInterfaceLanguage("en") {
            for word in ["this", "This"] {
                let host = try line.open("what is")
                for character in word { host.press(k(String(character), mods: character.isUppercase ? .shift : [])) }
                try #require(host.composer.engineState.isComposing, "\(line), \(word)")
                host.press(k(mark.key))
                #expect(line.text(host) == "what is \(word)\(mark.mark)", "\(line): \(line.text(host))")
                #expect(!host.composer.engineState.isComposing)
            }
        }
    }

    @Test(arguments: Line.allCases)
    func twoWordsInARowEndedByMarksHaveOneSpaceEach(line: Line) async throws {
        try await withInterfaceLanguage("en") {
            let host = try line.open("please")
            host.type("check ")
            host.type("this?")
            host.type("this!")
            #expect(line.text(host) == "please check this？this！", "\(line.text(host))")
        }
    }

    @Test(arguments: Line.allCases, ["你好", "please check ", "please (", "please，", ""])
    func aWordEndedByAMarkGetsNoSpaceAfterAnythingElse(line: Line, before: String) async throws {
        try await withInterfaceLanguage("en") {
            guard line != .followUp || !before.isEmpty else { return }
            let host = try line.open(before)
            host.type("this?")
            #expect(line.text(host) == before + "this？", "\(line): \(line.text(host))")
        }
    }

    @Test(arguments: Line.allCases)
    func chineseEndedByAMarkGetsNoSpace(line: Line) async throws {
        try await withInterfaceLanguage("en") {
            let host = try line.open("please check")
            host.type("nihao?")
            #expect(line.text(host) == "please check你好？", "\(line.text(host))")
        }
    }

    @Test(arguments: Line.allCases)
    func aMarkAloneGetsNoSpace(line: Line) async throws {
        try await withInterfaceLanguage("en") {
            let host = try line.open("please check")
            host.type("?")
            #expect(line.text(host) == "please check？", "\(line.text(host))")
        }
    }

    @Test(arguments: Line.allCases, PinyinScheme.allCases.filter { $0 != .full && $0 != .zhuyin })
    func inDoublePinyinNoSpaceIsAdded(line: Line, scheme: PinyinScheme) async throws {
        try await withInterfaceLanguage("en") {
            let host = try line.open("please check", scheme: scheme)
            host.type("this?")
            #expect(line.text(host) == "please checkthis？", "\(line), \(scheme): \(line.text(host))")
        }
    }

    @Test func shiftReturnInACommandsDraftKeepsTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Line.question.open("please check")
            host.type("this")
            host.press(Letters.shiftReturn)
            let after = Line.question.text(host)
            #expect((after + host.document).contains("please check this"), "draft \(after), document \(host.document)")
            if !host.composer.draft.isEmpty {
                host.type("now")
                #expect(!Line.question.text(host).contains("checkthis"), "\(host.composer.draft)")
            }
            #expect(host.composer.chatRounds.isEmpty, "nothing was asked")
        }
    }

    @Test func shiftReturnInACommandsDraftAddsNoSpaceAfterChinese() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Line.question.open("你好")
            host.type("this")
            host.press(Letters.shiftReturn)
            let text = Line.question.text(host) + host.document
            #expect(text.contains("你好this"), "\(text)")
        }
    }

    @Test(arguments: picks)
    func aTextReplacementKeepsTheSpace(_ way: (line: Line, pick: Pick)) async throws {
        try await withInterfaceLanguage("en") {
            for (before, wanted) in [("please check", "please check On my way!"), ("你好", "你好On my way!"),
                                     ("please check ", "please check On my way!"), ("please (", "please (On my way!")] {
                let host = try way.line.open(before)
                host.composer.textReplacements = { ["omw": Self.phrase] }
                host.type("omw")
                try way.pick.pick(Self.phrase, in: host)
                #expect(way.line.text(host) == wanted, "\(before): \(way.line.text(host))")
            }
        }
    }

    @Test(arguments: picks)
    func aChineseTextReplacementGetsNoSpace(_ way: (line: Line, pick: Pick)) async throws {
        try await withInterfaceLanguage("en") {
            let host = try way.line.open("please check")
            host.composer.textReplacements = { ["omw": "马上到"] }
            host.type("omw")
            try way.pick.pick("马上到", in: host)
            #expect(way.line.text(host) == "please check马上到", "\(way.line.text(host))")
        }
    }
}
