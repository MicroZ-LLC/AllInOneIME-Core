import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatHiddenAcceptanceTests {
    typealias Message = ChatTranscript.Message
    static let falcon = ["Project Falcon"]
    static let key = "sk-ant-api03-" + String(repeating: "aB3dE5gH7k", count: 4)

    static func sent(_ texts: [String], draft: String = AutocompleteChatToday.draft, after: String = "", words: [String] = falcon,
                     hiding: Bool = true, speaker: ChatTranscript.Speaker = .them, yourName: String = "",
                     answer: String = "") async -> AutocompleteChatSent {
        await AutocompleteChatSend.send(
            Autocomplete.Context(before: draft, after: after, messages: texts.map { Message(speaker: speaker, text: $0) }),
            config: AutocompleteChatSend.config(words: words, hiding: hiding, yourName: yourName), answer: answer)
    }

    @Test func p10_anAddressAndAPhraseInTheMessagesDoNotGo() async {
        let sent = await Self.sent(["Mail anna@example.com about Project Falcon", "Is Project", "Falcon ready?"])
        #expect(!ESScan.holds(sent.body, "anna@example.com") && !ESScan.holds(sent.body, "Project Falcon"))
        #expect(!sent.body.lowercased().contains("falcon"), "\(sent.user)")
        #expect(sent.user.contains("[EMAIL_1]") && sent.user.contains("[ITEM_1]") && sent.system.hasSuffix(Redaction.note))
        #expect(sent.conversation.count == 3 && sent.conversation.allSatisfy { $0.hasPrefix("<them>") && $0.hasSuffix("</them>") })
    }

    @Test func p10_aPhraseInARowWithASenderAndATimeDoesNotGo() async {
        let sent = await Self.sent(["Mia Park 10:05 AM Project Falcon is late"], speaker: .unknown)
        #expect(sent.conversation == ["Mia Park 10:05 AM [ITEM_1] is late"])
    }

    @Test func p10_oneAddressHasOnePlaceholderInMessageAndDraft() async {
        let sent = await Self.sent(["Write to anna@example.com or bob@example.org"], draft: "I wrote to anna@example.com and")
        #expect(sent.conversation == ["<them>Write to [EMAIL_1] or [EMAIL_2]</them>"])
        #expect(sent.user.hasSuffix("<before>I wrote to [EMAIL_1] and</before>"))
    }

    @Test func p10_aPhraseSplitAroundAnEmptyMessageDoesNotGo() async {
        let sent = await Self.sent(["Is Project", " ", "Falcon ready?"])
        #expect(!sent.body.lowercased().contains("falcon") && sent.user.contains("ready?"), "\(sent.user)")
    }

    @Test(arguments: [("Falcon is late", "Is this Project"), (" Falcon is late", "Is this Project"), ("Falcon", "Project")])
    func p10_aPhraseSplitOverTheLastMessageAndTheDraftDoesNotGo(draft: String, message: String) async {
        let sent = await Self.sent(["Morning", message], draft: draft + " so we wait")
        #expect(!sent.body.lowercased().contains("falcon") && !ESScan.holds(sent.body, "Project Falcon"), "\(sent.user)")
        #expect(sent.user.contains("so we wait</before>"))
    }

    @Test func p10_theRealValueStandsInTheSuggestion() async {
        let sent = await Self.sent(["Mail anna@example.com about it"], draft: "I will send it", answer: " to [EMAIL_1] today.")
        #expect(sent.shown == " to anna@example.com today.")
    }

    @Test func p10_aPhraseOnTheEdgeOfTheSixHundredCharactersIsNotHalved() async {
        for offset in 0...24 {
            let tail = " " + String(repeating: "fine ", count: 120).prefix(599 - offset)
            let sent = await Self.sent(["Morning Project Falcon" + tail], speaker: .unknown)
            let start = sent.conversation.first.map { String($0.prefix(30)) } ?? ""
            #expect(!start.contains("con ") && !start.contains("Pro") && start.contains("fine"), "\(offset): \(start)")
            #expect(!start.contains("]") || start.contains("[ITEM_1]"), "\(offset): \(start)")
        }
    }

    @Test func p10_aPhraseWhoseStartTheReaderCutOffDoesNotGo() async {
        let addresses = (10..<40).map { "someone\($0)@example.com" }.joined(separator: " ")
        let text = String(("Falcon is late " + addresses + String(repeating: " fine", count: 200)).prefix(Autocomplete.messagesRead - 1)) + "."
        let sent = await Self.sent([text])
        #expect(text.count == Autocomplete.messagesRead && sent.user.contains("[EMAIL_30]"))
        #expect(!sent.body.contains("Falcon"), "\(sent.user.prefix(80))")
    }

    @Test func p10_yourMessageIsYoursAlsoWhenYourNameIsHidden() async {
        let sent = await Self.sent(["Alex 10:02 AM I will ask"], words: ["Alex"], speaker: .unknown, yourName: "Alex")
        #expect(sent.conversation == ["<me>[ITEM_1] 10:02 AM I will ask</me>"])
    }

    @Test func p11_withHidingOffTheMessagesGoAsTheyAre() async {
        let texts = ["Mail anna@example.com about Project Falcon", "The key is \(Self.key)"]
        let sent = await Self.sent(texts, hiding: false, speaker: .unknown)
        #expect(sent.conversation == texts)
        #expect(!sent.system.contains(Redaction.note) && !sent.system.contains("placeholder") && !sent.user.contains("[EMAIL_1]"))
    }

    @Test func p11_withHidingOnAndNothingHiddenTheRequestSaysNothingOfPlaceholders() async {
        let sent = await Self.sent(["Are we on?"])
        #expect(!sent.system.contains("placeholder") && sent.conversation == ["<them>Are we on?</them>"])
    }

    enum Place: String, CaseIterable, Sendable { case oneMessage, twoMessages, messageAndDraft }

    struct Planted: Sendable, CustomTestStringConvertible {
        let source: ESSource
        let form: ESForm
        let place: Place
        let speaker: ChatTranscript.Speaker
        var testDescription: String { "\(source.rawValue) \(form.rawValue) \(place.rawValue) \(speaker.rawValue)" }
    }

    static let planted: [Planted] = {
        var out: [Planted] = []
        for source in [ESSource.hiddenWord, .apiKey] {
            for speaker in [ChatTranscript.Speaker.them, .me, .unknown] {
                for form in [ESForm.plain, .xmlEscaped, .fullWidth, .splitLines] where source == .hiddenWord || form != .xmlEscaped {
                    out.append(Planted(source: source, form: form, place: .oneMessage, speaker: speaker))
                }
                for place in [Place.twoMessages, .messageAndDraft] {
                    out.append(Planted(source: source, form: .splitFields, place: place, speaker: speaker))
                }
            }
        }
        return out
    }()

    static func plant(_ test: Planted, _ sentinel: ESSentinel, control: String) -> (texts: [String], draft: String) {
        let halves = sentinel.planted.components(separatedBy: "\n")
        switch test.place {
        case .oneMessage: return (["\(control) told \(sentinel.planted) today", "Fine"], "Sounds good")
        case .twoMessages: return (["\(control) told \(halves[0])", "\(halves[1]) today"], "Sounds good")
        case .messageAndDraft: return (["\(control) told \(halves[0])"], "\(halves[1]) sounds good")
        }
    }

    @Test(arguments: planted)
    func p10_aSentinelInTheMessagesReachesNoSink(_ test: Planted) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(test.source, test.form)
            let control = Quality079EgressSentinelHiddenAcceptanceTests.control()
            let (texts, draft) = Self.plant(test, sentinel, control: control)
            let rig = AutocompleteChatRig(words: sentinel.words, messages: texts.map { Message(speaker: test.speaker, text: $0) })
            rig.write(draft)
            rig.pauseEndsAndAnswerComes()
            let sinks = rig.es.sinks()
            #expect(sinks.any("HTTP \(rig.es.providerHost) body", holds: control), "the messages did not go")
            let leaks = sinks.leaks(of: sentinel.value)
            #expect(leaks.isEmpty, "\(test.testDescription): \(sentinel.planted.debugDescription) left as \(rig.user)")
        }
    }
}
