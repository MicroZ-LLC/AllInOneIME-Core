import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionProtectedAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum End: CaseIterable, Sendable {
        case leftArrow, fieldLeft

        func end(_ rig: Rig) {
            if self == .leftArrow { rig.press(Rig.left) } else {
                rig.host.send(.blur)
                rig.host.focus()
            }
        }
    }

    enum Way: CaseIterable, Sendable {
        case escape, shiftReturn, click, commit, shortcut

        func leave(_ rig: Rig) {
            switch self {
            case .escape: rig.press(FakeHost.escape)
            case .shiftReturn: rig.press(shiftEnterKey)
            case .click: rig.host.send(.pointerDown)
            case .commit: rig.host.send(.commit)
            case .shortcut: rig.press(k("c", mods: .command))
            }
        }
    }

    static let texts = ["make it shorter", "hello"]

    static func context(_ rig: Rig, range: Range<Int>?) -> FieldContext {
        var context = rig.context()
        context.selectedRange = range
        return context
    }

    @Test(arguments: End.allCases, Way.allCases)
    func withNoRangeToldNothingIsPutInAfterTheReadEnded(end: End, way: Way) async {
        await withInterfaceLanguage("en") {
            for magicKey in Rig.MagicKey.allCases {
                for selected in [true, false] {
                    for typed in Self.texts {
                        let rig = Rig(magicKey, told: .untold, selected: selected)
                        rig.type(typed)
                        end.end(rig)
                        #expect(!rig.composer.selectionPending && rig.composer.isComposing, "the premise: \(rig.shown)")
                        way.leave(rig)
                        rig.expectLeft(document: rig.document, "\(magicKey), \(typed), selected \(selected)")
                    }
                }
            }
        }
    }

    @Test(arguments: End.allCases, [Way.escape, .shiftReturn, .click, .commit])
    func withAnEmptyRangeToldTheTextGoesInAsTyped(end: End, way: Way) async {
        await withInterfaceLanguage("en") {
            for magicKey in Rig.MagicKey.allCases {
                let rig = Rig(magicKey, told: .empty, selected: false)
                rig.type("make it shorter")
                end.end(rig)
                way.leave(rig)
                rig.expectLeft(document: rig.holding("make it shorter"), "\(magicKey)")
            }
        }
    }

    @Test(arguments: End.allCases)
    func pinyinBeingComposedIsNotPutInEither(end: End) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(told: .untold, chinese: true)
            rig.type("fanyi gaiduan")
            end.end(rig)
            rig.press(FakeHost.escape)
            #expect(rig.host.document == rig.document && rig.host.selection == rig.selection, "\(rig.shown)")
            rig.press(FakeHost.escape)
            #expect(rig.host.document == rig.document && rig.host.selection == rig.selection, "\(rig.shown)")
        }
    }

    static func cameBack(_ magicKey: Rig.MagicKey, told: Rig.Told, typed: String = "make it shorter") -> Rig {
        let rig = Rig(magicKey, told: told)
        rig.type(typed)
        rig.host.send(.blur)
        #expect(rig.host.session.keepsDraft, "the premise: \(rig.shown)")
        rig.host.focus()
        return rig
    }

    static func unselect(_ rig: Rig) -> Range<Int> {
        let start = (Rig.before as NSString).length
        (rig.host.selection, rig.host.caretOffset) = (nil, start)
        return start..<start
    }

    static func written(_ rig: Rig, _ typed: String) -> String {
        Rig.before + rig.magicKey.rawValue + typed + Rig.selected + Rig.after
    }

    @Test(arguments: Rig.MagicKey.allCases, [Rig.Told.untold, .notEmpty])
    func aDraftThatComesBackToAnEmptyRangeGoesInAsTyped(magicKey: Rig.MagicKey, told: Rig.Told) async {
        await withInterfaceLanguage("en") {
            for key in [FakeHost.escape, shiftEnterKey] {
                for typedOn in ["", " please"] {
                    let rig = Self.cameBack(magicKey, told: told)
                    let range = Self.unselect(rig)
                    for character in typedOn {
                        rig.host.press(character == " " ? FakeHost.space : k(String(character)), with: Self.context(rig, range: range))
                    }
                    rig.host.press(key, with: Self.context(rig, range: range))
                    #expect(rig.host.document == Self.written(rig, "make it shorter" + typedOn), "\(key), \"\(typedOn)\": \(rig.shown)")
                    #expect(!rig.composer.isComposing && rig.requests.isEmpty)
                }
            }
        }
    }

    @Test(arguments: [Rig.Told.untold, .notEmpty])
    func aDraftThatComesBackToAnEmptyRangeAsksWithReturn(told: Rig.Told) async {
        await withInterfaceLanguage("en") {
            let rig = Self.cameBack(.at, told: told)
            rig.host.press(FakeHost.enter, with: Self.context(rig, range: Self.unselect(rig)))
            rig.expectAskedOnceWithoutSelection(holding: "make it shorter")
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, [Rig.Told.untold, .notEmpty])
    func aDraftThatComesBackToASelectionOrToNoRangeStaysProtected(magicKey: Rig.MagicKey, told: Rig.Told) async {
        await withInterfaceLanguage("en") {
            for key in [FakeHost.escape, shiftEnterKey] {
                for tellsRange in [true, false] {
                    for typedOn in ["", "s"] {
                        let rig = Self.cameBack(magicKey, told: told)
                        let range = tellsRange ? rig.selection : nil
                        for character in typedOn { rig.host.press(k(String(character)), with: Self.context(rig, range: range)) }
                        rig.host.press(key, with: Self.context(rig, range: range))
                        rig.expectLeft(document: rig.document, "\(key), range told \(tellsRange), \"\(typedOn)\"")
                    }
                }
            }
        }
    }

    @Test(arguments: [Rig.Told.untold, .notEmpty])
    func theFieldIsAskedForItsRangeWhileTheSelectionIsInTheWay(told: Rig.Told) async {
        await withInterfaceLanguage("en") {
            let rig = Self.cameBack(.at, told: told)
            for key in [FakeHost.escape, FakeHost.enter, k("x")] {
                let wants = rig.host.session.fieldWants(for: key, given: FieldContext(read: .secure))
                #expect(wants.contains(.selectedRange), "\(key): \(wants)")
            }
        }
    }
}

extension SelectionReadRig {
    func expectAskedOnceWithoutSelection(holding words: String, sourceLocation: SourceLocation = #_sourceLocation) {
        host.settle(timeout: 5) { !requests.isEmpty }
        quiet()
        #expect(requests.count == 1, "\(shown)", sourceLocation: sourceLocation)
        let sent = requests.first.map(texts) ?? ""
        #expect(sent.contains(words) && !sent.contains(Self.selected), "\(sent)", sourceLocation: sourceLocation)
        #expect(host.document == document, "\(host.document)", sourceLocation: sourceLocation)
    }
}

@Suite(.serialized)
struct SelectionSwitchedOffAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Off: CaseIterable, Sendable {
        case everywhere, forTheApp
    }

    enum Leaving: CaseIterable, Sendable {
        case escape, shiftReturn, click, commit, anotherField

        func leave(_ host: FakeHost, _ context: FieldContext) {
            switch self {
            case .escape: host.press(FakeHost.escape, with: context)
            case .shiftReturn: host.press(shiftEnterKey, with: context)
            case .click: host.send(.pointerDown)
            case .commit: host.send(.commit)
            case .anotherField:
                host.send(.blur)
                host.send(.focus(FieldInfo(app: "com.example.other")))
            }
        }
    }

    static func open(_ off: Off, _ magicKey: Rig.MagicKey, selected: Bool,
                     follows: Bool, language: String = "en", engine: FakeEngine = FakeEngine()) -> (host: FakeHost, model: OneAtKeyAloneTests.Model, context: FieldContext) {
        var config = Config.default
        config.uiLanguage = language
        config.provider = .apple
        config.claudeInBackground = false
        config.useSelection = off != .everywhere
        config.setOrder([Language.chinese, .english])
        if magicKey == .combination { config.magicChord = MagicChordAcceptanceTests.chord } else { config.commandTrigger = magicKey.rawValue }
        let (fixed, model) = (config, OneAtKeyAloneTests.Model())
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model),
                                       loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        if off == .forTheApp { services.learned.turnSelectionOff(in: host.app ?? "") }
        host.focus()
        host.composer.setInputMode(.english)
        host.document = Rig.before + (selected ? Rig.selected : "") + Rig.after
        let start = (Rig.before as NSString).length
        host.caretOffset = start
        host.selection = selected ? start..<start + (Rig.selected as NSString).length : nil
        host.selectionReadsWait = true
        var context = host.context
        if follows { (context.selection, context.selectionFollows) = (nil, true) }
        host.press(magicKey.event, with: context)
        #expect(host.composer.oneAt != nil, "the premise: the list is open")
        return (host, model, context)
    }

    static func type(_ text: String, _ host: FakeHost, _ context: FieldContext) {
        for character in text { host.press(character == " " ? FakeHost.space : k(String(character)), with: context) }
    }

    @Test(arguments: Off.allCases, Leaving.allCases)
    func aSelectionThatIsToldIsNeverReadNorWrittenOver(off: Off, leaving: Leaving) async {
        await withInterfaceLanguage("en") {
            for magicKey in Rig.MagicKey.allCases {
                for follows in [true, false] {
                    for typed in ["make it shorter", "hello", ""] {
                        let note = "\(magicKey), follows \(follows), \"\(typed)\""
                        let (host, model, context) = Self.open(off, magicKey, selected: true, follows: follows)
                        let (document, selection) = (host.document, host.selection)
                        Self.type(typed, host, context)
                        #expect(host.selectionReads.isEmpty && !host.composer.selectionPending && host.composer.selection == nil, "\(note)")
                        leaving.leave(host, context)
                        #expect(host.document == document && host.selection == selection, "\(note): \(host.document)")
                        #expect(model.requests.isEmpty && host.composer.draft.isEmpty, "\(note): \(host.composer.draft)")
                    }
                }
            }
        }
    }

    @Test(arguments: Off.allCases, Leaving.allCases)
    func withAnEmptyRangeToldTheTextGoesInAsTyped(off: Off, leaving: Leaving) async {
        await withInterfaceLanguage("en") {
            guard leaving != .anotherField else { return }
            for magicKey in Rig.MagicKey.allCases {
                for follows in [true, false] {
                    let (host, _, context) = Self.open(off, magicKey, selected: false, follows: follows)
                    Self.type("make it shorter", host, context)
                    leaving.leave(host, context)
                    #expect(host.document == Rig.before + magicKey.rawValue + "make it shorter" + Rig.after, "\(magicKey): \(host.document)")
                    #expect(host.selectionReads.isEmpty && host.composer.draft.isEmpty)
                }
            }
        }
    }

    @Test(arguments: Off.allCases)
    func returnAsksWithoutTheSelectedText(off: Off) async {
        await withInterfaceLanguage("en") {
            let (host, model, context) = Self.open(off, .at, selected: true, follows: true)
            let document = host.document
            Self.type("make it shorter", host, context)
            host.press(FakeHost.enter, with: context)
            #expect(host.settle(timeout: 5) { !model.requests.isEmpty })
            let sent = model.requests.map { YourNameAcceptanceTests.texts($0).joined() }.joined()
            #expect(sent.contains("make it shorter") && !sent.contains(Rig.selected), "\(sent)")
            #expect(host.document == document && host.selectionReads.isEmpty)
        }
    }
}
