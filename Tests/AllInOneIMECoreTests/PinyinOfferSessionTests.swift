import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PinyinOfferSessionTests {
    typealias Keys = InlineAnswerSessionTests
    static let letters = "womingtiandao", chinese = "我明天到"
    static let delete = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")

    struct Rig {
        var host: FakeHost
        var clock: Uptime
        var model: CloudModel

        func pauseEnds() {
            clock.advance(0.3)
            host.fireTimers { if case .pinyinOffer = $0 { true } else { false } }
        }

        func write(_ text: String) {
            host.type(text)
            pauseEnds()
        }

        func take() -> Bool {
            clock.advance(0.5)
            return host.press(Keys.tab)
        }

        var input: Input { host.composer.input }
    }

    func rig(_ document: String = "", app: String = "com.tinyspeck.slackmacgap", terminal: Bool = false, passwordField: Bool = false, on: Bool = true,
             change: (inout Config) -> Void = { _ in }) -> Rig {
        var config = Config.default
        config.provider = .apple
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = nil
        config.setTrial(.pinyinOffer, on: on)
        change(&config)
        let fixed = config, clock = Uptime(), model = CloudModel { _ in " and more." }
        var services = SessionServices(converter: model.converter { fixed }, loadSettings: { fixed })
        services.levelOne = {
            let engine = FakeEngine()
            engine.dictionary.merge([Self.letters: [Self.chinese], "womenmingtiandao": ["我们明天到"],
                                     "womenmingtiankai": ["我们明天开"], "women": ["我们"], "kai": ["开"], "mingtiankai": ["明天开"],
                                     "zhege": ["这个"], "wolaixiu": ["我来修"], "ba": ["吧"]]) { $1 }
            return .engine(engine)
        }
        services.uptime = { clock.now }
        services.buttonUsedWithin = { _ in false }
        services.pointerUsedWithin = { _ in false }
        services.autocomplete = AutocompleteStore()
        let host = FakeHost(services: services)
        (host.app, host.terminal, host.passwordField) = (app, terminal, passwordField)
        host.appTypesKeys = true
        host.readsWhatIsWanted = true
        host.document = document
        host.focus()
        host.composer.setInputMode(.english)
        return Rig(host: host, clock: clock, model: model)
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en") { try body() } }

    @Test func tabTurnsTheLettersIntoChineseAndSwitches() async {
        await inEnglish {
            let r = rig("Sure. ")
            r.host.type(Self.letters)
            #expect(r.host.offer == nil, "only once the typing pauses")
            r.pauseEnds()
            #expect(r.host.offer == SessionOffer(kind: .chinese, text: "Turn into Chinese: \(Self.chinese)"))
            #expect(r.host.document == "Sure. " + Self.letters, "nothing changes by itself")
            #expect(r.take())
            #expect(r.host.document == "Sure. " + Self.chinese && r.host.offer == nil)
            #expect(r.input == .language(.chinese) && r.host.replacementsChecked == 1)
            #expect(r.model.requests.isEmpty, "no AI is asked")
        }
    }

    @Test(arguments: [("wo mingtian dao ", "我明天到"), ("women mingtian dao", "我们明天到"), ("womingtiandao ", "我明天到")])
    func wordsApartAndABlankAfter(typed: String, chinese: String) async {
        await inEnglish {
            let r = rig()
            r.write(typed)
            #expect(r.host.offer != nil && r.take())
            #expect(r.host.document == chinese)
        }
    }

    @Test(arguments: [
        ("women mingtian kai meeting", "我们明天开 meeting"), ("women mingtian kai meeting ", "我们明天开 meeting "),
        ("women mingtian kai meeting ba", "我们明天开 meeting 吧"), ("women mingtian kai Zoom meeting ba ", "我们明天开 Zoom meeting 吧"),
    ])
    func englishAmongPinyinStays(typed: String, written: String) async {
        await inEnglish {
            let r = rig("Sure. ")
            r.write(typed)
            #expect(r.host.offer?.text == "Turn into Chinese: \(written)" && r.host.document == "Sure. " + typed)
            #expect(r.take() && r.host.document == "Sure. " + written && r.input == .language(.chinese))
        }
    }

    @Test func anEarlierWordTheAppCorrectedKeepsTheLastPinyin() async {
        await inEnglish {
            let r = rig()
            r.host.type("teh " + Self.letters)
            r.host.document = "the " + Self.letters
            r.pauseEnds()
            #expect(r.host.offer != nil && r.take() && r.host.document == "the " + Self.chinese)
        }
    }

    @Test func ignoredItLeavesEveryKeyToTheApp() async {
        await inEnglish {
            let r = rig()
            r.write(Self.letters)
            r.clock.advance(0.5)
            #expect(!r.host.press(FakeHost.space) && r.host.offer == nil)
            r.pauseEnds()
            #expect(r.host.offer != nil)
            let enter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
            #expect(!r.host.press(enter) && r.host.offer == nil && r.input == .language(.english))
            #expect(r.host.document.hasPrefix(Self.letters))
        }
    }

    @Test func escapeDeclinesTheseLettersOnly() async {
        await inEnglish {
            let r = rig()
            r.write(Self.letters)
            r.clock.advance(0.5)
            #expect(r.host.press(Keys.escape) && r.host.offer == nil)
            r.write(" ")
            #expect(r.host.offer == nil)
            r.host.document = ""
            r.host.focus()
            r.host.composer.setInputMode(.english)
            r.write(Self.letters)
            #expect(r.host.offer == nil)
            r.write(" ")
            r.host.document = ""
            r.host.focus()
            r.host.composer.setInputMode(.english)
            r.write("women mingtian dao")
            #expect(r.host.offer != nil)
        }
    }

    @Test func escapeHoldsWhereTheSystemCapitalized() async {
        await inEnglish {
            let r = rig()
            r.host.type(Self.letters)
            r.host.document = "Womingtiandao"
            r.pauseEnds()
            r.clock.advance(0.5)
            #expect(r.host.offer != nil && r.host.press(Keys.escape) && r.host.offer == nil)
            r.host.press(Self.delete)
            r.host.document.removeLast()
            r.write("o")
            #expect(r.host.document == "Womingtiandao" && r.host.offer == nil)
        }
    }

    @Test func tabIsTheAppsWithoutAnOffer() async {
        await inEnglish {
            let r = rig()
            r.write("thanks for the language release")
            #expect(r.host.offer == nil && !r.take())
            r.host.type(Self.letters)
            #expect(!r.host.press(Keys.tab), "before the pause ends")
            #expect(r.input == .language(.english))
        }
    }

    @Test func otherTextInItsPlaceIsLeftAlone() async {
        await inEnglish {
            let r = rig()
            r.write(Self.letters)
            r.host.document = "something else entirely"
            #expect(r.take())
            #expect(r.host.document == "something else entirely")
        }
    }

    @Test(arguments: ["terminal", "code editor", "password manager", "password field", "no Chinese", "shuangpin"])
    func notOfferedThere(place: String) async {
        await inEnglish {
            let r = switch place {
            case "terminal": rig(app: "com.apple.Terminal", terminal: true)
            case "code editor": rig(app: "com.microsoft.VSCode")
            case "password manager": rig(app: "com.1password.1password")
            case "password field": rig(passwordField: true)
            case "no Chinese": rig { $0.setOrder([Language.english]) }
            default: rig { $0.pinyinScheme = PinyinScheme.xiaohe.rawValue }
            }
            r.write(Self.letters)
            #expect(r.host.offer == nil && !r.take() && r.host.document == Self.letters)
        }
    }

    @Test func onlyWhereTheFieldTellsItsText() async {
        await inEnglish {
            let silent = rig(app: "com.tencent.xinWeChat")
            silent.host.tellsNoText = true
            silent.write(Self.letters)
            #expect(silent.host.offer == nil && !silent.take())
            let r = rig(app: "com.tencent.xinWeChat")
            r.host.cannotTellPasswordField = true
            r.write(Self.letters)
            #expect(r.host.offer != nil && r.take() && r.host.document == Self.chinese)
        }
    }

    @Test func notInTheMiddleOfAWord() async {
        await inEnglish {
            let r = rig("Sure")
            r.write(Self.letters)
            #expect(r.host.offer == nil)
        }
    }

    @Test(arguments: ["please send me the report tomorrow", "ni", "womingtian"])
    func allSelectedAndDeletedWithOnlyTheDeletionSeen(before: String) async {
        await inEnglish {
            let r = rig()
            r.host.type(before)
            #expect(!r.host.press(Self.delete))
            r.host.document = ""
            r.write(Self.letters)
            #expect(r.host.offer != nil && r.take())
            #expect(r.host.document == Self.chinese)
        }
    }

    @Test(arguments: ["women mingtian kai meeting", "please send the report", "ni"])
    func theWholeNextSentenceAfterAllWasSelectedAndDeleted(before: String) async {
        await inEnglish {
            let r = rig()
            r.write(before)
            if r.host.offer != nil {
                r.clock.advance(0.5)
                #expect(r.host.press(Keys.escape))
            }
            for cleared in ["", "zq"] {
                r.host.type(cleared)
                r.host.press(Self.delete)
                r.host.document = ""
            }
            r.write("zhege bug wo lai xiu")
            #expect(r.host.offer?.text == "Turn into Chinese: 这个 bug 我来修")
            #expect(r.take() && r.host.document == "这个 bug 我来修")
        }
    }

    @Test func typedOverASelectionOnlyTheAppSaw() async {
        await inEnglish {
            let r = rig()
            r.write("please send the report")
            r.host.document = ""
            r.write("women mingtian kai meeting")
            #expect(r.host.offer?.text == "Turn into Chinese: 我们明天开 meeting")
            #expect(r.take() && r.host.document == "我们明天开 meeting")
        }
    }

    @Test func oneWordTypedOverASelectionOnlyTheAppSaw() async {
        await inEnglish {
            let r = rig()
            r.write("please send the report")
            r.host.document = ""
            r.write(Self.letters)
            #expect(r.host.offer != nil && r.take() && r.host.document == Self.chinese)
        }
    }

    @Test func aWordCorrectedByClickingIntoIt() async {
        await inEnglish {
            let r = rig()
            r.write("women mingtain kai meeting")
            r.host.document = "Women mingtian kai meeting"
            r.write(" ba")
            #expect(r.host.offer?.text == "Turn into Chinese: 我们明天开 meeting 吧")
            #expect(r.take() && r.host.document == "我们明天开 meeting 吧")
        }
    }

    @Test(arguments: ["zhangwei shuo womingtiandao ", "ask zhangwei about mingming. Women mingtian kai meeting ", "womingtiandao "])
    func onlyWhatWasTypedIsReplaced(there: String) async {
        await inEnglish {
            let r = rig()
            r.write("women mingtian kai meeting")
            r.host.document = there
            r.write("ba")
            #expect(r.host.offer == nil && !r.take() && r.host.document == there + "ba")
            r.host.document = there
            r.write(" " + Self.letters)
            #expect(r.host.offer?.text == "Turn into Chinese: \(Self.chinese)")
            #expect(r.take() && r.host.document == there + " " + Self.chinese)
        }
    }

    @Test func typedElsewhereAfterAClick() async {
        await inEnglish {
            let r = rig()
            r.write("women mingtian kai meeting")
            r.host.document = "thanks for the report"
            r.write(" ba")
            #expect(r.host.offer == nil && !r.take() && r.host.document == "thanks for the report ba")
        }
    }

    @Test func aLetterCorrectedInTheMiddleKeepsTheWhole() async {
        await inEnglish {
            let r = rig("Sure. ")
            r.host.type("womimg")
            for _ in 0..<2 {
                r.host.press(Self.delete)
                r.host.document.removeLast()
            }
            r.write("ngtiandao")
            #expect(r.host.offer != nil && r.take())
            #expect(r.host.document == "Sure. " + Self.chinese)
        }
    }

    @Test func pinyinJoinedToOtherLettersAfterADeletionIsLeftAlone() async {
        await inEnglish {
            let r = rig()
            r.host.type("tomorrow")
            r.host.press(Self.delete)
            r.host.document.removeLast()
            r.write(Self.letters)
            #expect(r.host.offer == nil && !r.take())
            #expect(r.host.document == "tomorro" + Self.letters)
        }
    }

    @Test func aSentenceTheSystemCapitalized() async {
        await inEnglish {
            let r = rig()
            r.host.type("wo mingtian dao")
            r.host.document = "Wo mingtian dao"
            r.pauseEnds()
            #expect(r.host.offer != nil && r.take())
            #expect(r.host.document == Self.chinese && r.host.replacementsChecked == 1)
        }
    }

    @Test(arguments: [("", false), ("\nmore below", false), (" world", true)])
    func itTellsWhetherTextFollows(after: String, follows: Bool) async {
        await inEnglish {
            let r = rig("hello " + after)
            r.host.caretOffset = 6
            r.write(Self.letters)
            #expect(r.host.offer?.textFollows == follows)
            #expect(r.take() && r.host.document == "hello " + Self.chinese + after)
        }
    }

    func reading(_ r: Rig) -> Int { r.host.session.pinyinOffer.reading ?? 0 }

    @Test(arguments: [("com.google.Chrome", true), ("com.apple.TextEdit", false)])
    func onlyABrowsersFieldThatIsNotToldAsksThePage(app: String, asks: Bool) async {
        await inEnglish {
            let r = rig(app: app)
            (r.host.cannotTellPasswordField, r.host.fieldReadsWait) = (true, true)
            r.write(Self.letters)
            #expect(!r.host.session.pinyinOfferAsksThePage(1))
            #expect(r.host.session.pinyinOfferAsksThePage(reading(r)) == asks)
        }
    }

    @Test func aPageIsAskedOnceInAField() async {
        await inEnglish {
            let r = rig(app: "com.google.Chrome")
            (r.host.cannotTellPasswordField, r.host.fieldReadsWait) = (true, true)
            r.write(Self.letters)
            #expect(r.host.session.pinyinOfferAsksThePage(reading(r)))
            r.write(" " + Self.letters)
            #expect(!r.host.session.pinyinOfferAsksThePage(reading(r)), "not while it answers")
            r.host.answerFieldReads()
            r.write(" ")
            #expect(!r.host.session.pinyinOfferAsksThePage(reading(r)), "nor once it didn't tell")
            #expect(r.host.offer == nil)
            r.host.document = ""
            r.host.focus()
            r.host.composer.setInputMode(.english)
            r.write(Self.letters)
            #expect(r.host.session.pinyinOfferAsksThePage(reading(r)), "another field is asked for itself")
        }
    }

    @Test(arguments: [(0.3, true), (0.1, false)])
    func aLateAnswerOffersOnceTheTypingPauses(since: Double, offers: Bool) async throws {
        try await inEnglish {
            let r = rig(app: "com.google.Chrome")
            (r.host.cannotTellPasswordField, r.host.fieldReadsWait) = (true, true)
            r.write(Self.letters)
            let asked = reading(r)
            #expect(r.host.session.pinyinOfferAsksThePage(asked))
            r.host.type(" ")
            r.clock.advance(since)
            (r.host.cannotTellPasswordField, r.host.fieldReadsWait) = (false, false)
            var told = r.host.context
            told.field = FieldInfo(app: "com.google.Chrome", terminal: false)
            r.host.send(.field(told, id: asked, focus: r.host.session.fieldSession))
            #expect((r.host.offer != nil) == offers)
            r.pauseEnds()
            #expect(r.host.offer != nil && r.take() && r.host.document == Self.chinese)
        }
    }

    @Test func aBrowserThatDoesNotTellOffersNothing() async {
        await inEnglish {
            let r = rig(app: "com.google.Chrome")
            r.host.cannotTellPasswordField = true
            r.write(Self.letters)
            #expect(r.host.offer == nil && !r.take(), "it may be a password")
            r.host.cannotTellPasswordField = false
            r.host.document = ""
            r.write(" " + Self.letters)
            #expect(r.host.offer != nil)
            r.host.cannotTellPasswordField = true
            r.write(" ")
            #expect(r.host.offer != nil, "told once, the field is known")
            r.host.fieldReadsWait = true
            r.write(Self.letters)
            #expect(!r.host.session.pinyinOfferAsksThePage(reading(r)))
        }
    }

    @Test func noKeyWaitsForTheField() async {
        await inEnglish {
            let r = rig("Sure. ")
            r.host.type("thanks womingtiandao")
            #expect(r.host.fieldReads == 0)
            r.pauseEnds()
            #expect(r.host.fieldReads == 1 && r.host.offer != nil)
        }
    }

    @Test func aClickOrLeavingTakesItDown() async {
        await inEnglish {
            let r = rig()
            r.write(Self.letters)
            r.host.send(.pointerDown)
            #expect(r.host.offer == nil)
            r.host.document = ""
            r.write(Self.letters)
            #expect(r.host.offer != nil)
            r.host.send(.blur)
            #expect(r.host.offer == nil)
        }
    }

    @Test func itWorksWithNoAIInTheApp() async {
        await inEnglish {
            let r = rig { $0.appProfiles = ["com.tinyspeck.slackmacgap": AppProfile(noAI: true)] }
            r.write(Self.letters)
            #expect(r.host.offer != nil && r.take() && r.host.document == Self.chinese)
        }
    }

    @Test(arguments: ["com.tinyspeck.slackmacgap", "com.google.Chrome", "com.apple.TextEdit", "com.tencent.xinWeChat"])
    func switchedOffNothingOfItHappens(app: String) async {
        await inEnglish {
            let r = rig("Sure. ", app: app, on: false)
            for text in [Self.letters, "wo mingtian dao ", "thanks, womenmingtiandao"] {
                r.write(text)
                #expect(r.host.offer == nil && !r.take(), "Tab is the app's")
                #expect(!r.host.press(Keys.escape), "Esc is the app's")
                #expect(r.input == .language(.english))
            }
            #expect(r.host.document == "Sure. " + Self.letters + "wo mingtian dao thanks, womenmingtiandao")
            #expect(r.host.session.pinyinOffer.typed == TypedPinyin(), "no letters are kept")
            #expect(!r.host.outputs.contains(where: Self.isOfThePinyinOffer))
        }
    }

    @Test func switchedOffWhileShownItGoesWithTheNextKey() async {
        await inEnglish {
            let r = rig()
            r.write(Self.letters)
            #expect(r.host.offer != nil)
            r.host.session.services.loadSettings = { .default }
            r.clock.advance(0.5)
            #expect(!r.take() && r.host.offer == nil && r.host.document == Self.letters)
            #expect(r.input == .language(.english))
        }
    }

    static func isOfThePinyinOffer(_ output: SessionOutput) -> Bool {
        switch output {
        case .startTimer(.pinyinOffer, _), .offer, .checkNextReplace, .replace: true
        case let .readField(id, _): id <= PinyinOfferField.firstReading
        default: false
        }
    }
}
