import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteWordsAcceptanceTests {
    static let english: [Autocomplete.Reason: String] = [
        .signIn: CloudAutocomplete.signIn, .turnOnAgain: CloudAutocomplete.turnOnAgain, .usedUp: CloudAutocomplete.usedUp,
    ]
    static let chinese: [Autocomplete.Reason: String] = [
        .signIn: "登录 AllInOneIME 后才能用", .turnOnAgain: "续写现在用 AllInOneIME Cloud，请重新打开", .usedUp: "今天的续写次数用完了",
    ]
    static let near = "Each pause sends the text near the caret to AllInOneIME Cloud"
    static let messages = "In chat apps it can read, such as Slack and WhatsApp, the last messages go too, other people's included"
    static let hidden = "Hidden words are removed first"

    @Test(arguments: Autocomplete.Reason.allCases)
    func r3r4r6_eachReasonHasItsText(_ reason: Autocomplete.Reason) throws {
        let text = try #require(Self.english[reason])
        #expect(Autocomplete.Words(language: "en").reason(reason) == text)
        #expect(Autocomplete.Words(language: "zh-Hans").reason(reason) == Self.chinese[reason])
        for language in ["de", "es", "fr", "ja", "ko", "pt-BR", "zh-Hant"] {
            let translated = CatalogLookupForTests.tables[language]?[text] ?? ""
            #expect(!translated.isEmpty && translated != text, "\(language): “\(text)” isn't translated")
            #expect(reason == .usedUp || translated.contains("AllInOneIME"), "\(language): \(translated)")
        }
    }

    @Test func r7_withTheCloudTheSwitchSaysWhereTheTextGoes() {
        let words = Autocomplete.Words(language: "en")
        let config = AutocompleteChatSend.config { $0.provider = .hosted }
        #expect(words.destinationLines(config) == [Self.near, Self.messages, Self.hidden])
        #expect(words.destination(config) == [Self.near, Self.messages, Self.hidden].map { $0 + "." }.joined(separator: " "))
        let bare = AutocompleteChatSend.config(hiding: false) { ($0.provider, $0.agentPageContext) = (.hosted, false) }
        #expect(words.destinationLines(bare) == [Self.near])
        #expect(Autocomplete.Words(language: "zh-Hans").destinationLines(bare) == ["每次停顿会把光标附近的文字发给 AllInOneIME Cloud"])
    }

    @Test func r7_noTextSaysThatTheCloudStaysOnThisMac() {
        for language in InterfaceLanguage.builtIn {
            let words = Autocomplete.Words(language: language)
            let config = AutocompleteChatSend.config { $0.provider = .apple }
            for text in words.destinationLines(config) {
                #expect(!text.contains("Apple") && !text.contains("this Mac") && !text.contains("本机"), "\(language): \(text)")
            }
        }
    }

    @Test(arguments: Provider.allCases)
    func l4_theNoteUnderACLISpeaksOnlyOfRewritingAndTranslating(_ fast: Provider) async {
        let english = await withInterfaceLanguage("en") { (AIChoice.fallbackNote(fast), AIChoice.provider(fast).name) }
        #expect(english.0 == "What has to be fast (rewriting, translating) uses \(english.1).")
        let chinese = await withInterfaceLanguage("zh") { (AIChoice.fallbackNote(fast), AIChoice.provider(fast).name) }
        #expect(chinese.0 == "改写、翻译这些要快的，自动用「\(chinese.1)」。")
        let slow = await withInterfaceLanguage("en") { AIChoice.fallbackNote(nil) }
        #expect(slow == "With no faster AI, rewriting and translating go to the CLI, more slowly.")
    }

    static func doctor(_ config: Config, signedIn: Bool, chinese: Bool = false) -> String {
        var facts = Doctor.Facts()
        facts.config = config
        facts.keySaved = [.hosted: signedIn]
        facts.apple = .available
        return Doctor.findings(facts, chinese: chinese).filter { $0.area == .provider }.map { $0.title + "\n" + ($0.detail ?? "") }.joined(separator: "\n")
    }

    @Test(arguments: [false, true])
    func r7_troubleshootSaysWhyAutocompleteIsOff(behindACLI: Bool) {
        CloudAutocomplete.onMac {
            func config(_ change: (inout Config) -> Void = { _ in }) -> Config {
                CloudAutocomplete.config {
                    if behindACLI { $0.questionBackend = .claudeSession }
                    change(&$0)
                }
            }
            let signedOut = Self.doctor(config(), signedIn: false)
            #expect(signedOut.contains(CloudAutocomplete.signIn), "\(signedOut)")
            #expect(Self.doctor(config(), signedIn: false, chinese: true).contains("登录 AllInOneIME 后才能用"))
            let notAgreed = Self.doctor(config { $0.cloudAutocompleteMac = nil }, signedIn: true)
            #expect(notAgreed.contains("Now uses AllInOneIME Cloud. Each pause sends the text near the caret to AllInOneIME Cloud"), "\(notAgreed)")
            #expect(!notAgreed.contains(CloudAutocomplete.turnOnAgain) && !notAgreed.contains(CloudAutocomplete.signIn), "\(notAgreed)")
            for fine in [Self.doctor(config(), signedIn: true), Self.doctor(config { $0.turnAutocomplete(false) }, signedIn: false)] {
                #expect(!fine.contains(CloudAutocomplete.signIn) && !fine.contains(CloudAutocomplete.turnOnAgain), "\(fine)")
            }
        }
    }

    @Test(arguments: Provider.allCases)
    func l2l3_troubleshootSaysTheSameWhateverAITheCommandsUse(_ provider: Provider) {
        CloudAutocomplete.onMac {
            let agreed = CloudAutocomplete.config { $0.provider = provider }
            #expect(Self.doctor(agreed, signedIn: false).contains(CloudAutocomplete.signIn))
            let again = Self.doctor(CloudAutocomplete.config { ($0.provider, $0.cloudAutocompleteMac) = (provider, nil) }, signedIn: true)
            #expect(again.contains("Now uses AllInOneIME Cloud. Each pause sends the text near the caret to AllInOneIME Cloud"), "\(again)")
            let fine = Self.doctor(agreed, signedIn: true)
            #expect(!fine.contains(CloudAutocomplete.signIn) && !fine.contains("Now uses AllInOneIME Cloud"), "\(fine)")
        }
    }

    @Test func r7_troubleshootKnowsTheMarkersKey() {
        #expect(Doctor.knownConfigKeys.contains("cloudAutocompleteMac"))
    }
}
