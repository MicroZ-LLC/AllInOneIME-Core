import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct EgressTests {
    static let words = RedactionSettings(enabled: true, customWords: ["Zorquil Vexmar"])

    @Test func nothingHiddenGoesAsItIs() {
        let texts = ["Note Zorquil ", "\nVexmar end"]
        #expect(Egress.check(texts, to: .handOff, settings: RedactionSettings(enabled: false, customWords: ["Zorquil Vexmar"])).sent(texts) == texts)
        let verdict = Egress.check(["call me at noon"], to: .provider, settings: Self.words)
        guard case .asIs = verdict else { Issue.record("\(verdict)"); return }
        #expect(verdict.sent(["call me at noon"]) == ["call me at noon"] && verdict.restore == nil && verdict.hiddenCount == 0)
    }

    @Test func aPhraseAcrossTheCutIsHiddenWithTheTextItStartsIn() throws {
        let texts = ["Note Zorquil ", "\nVexmar end"]
        let verdict = Egress.check(texts, to: .provider, settings: Self.words)
        #expect(verdict.sent(texts) == ["Note [ITEM_1]", " end"] && verdict.hiddenCount == 1)
        let restore = try #require(verdict.restore)
        #expect(restore.restore("Note [ITEM_1] again") == "Note Zorquil \nVexmar again")
        let mails = Egress.check(["mail ann@example.com or ", "bob@example.org today"], to: .provider, settings: RedactionSettings(enabled: true))
        #expect(mails.sent([]) == ["mail [EMAIL_1] or ", "[EMAIL_2] today"])
        let three = Egress.check(["a Zorquil", " ", "Vexmar b"], to: .provider, settings: Self.words)
        #expect(three.sent([]) == ["a [ITEM_1]", "", " b"])
    }

    @Test func aHandOffKeepsItsPlaceholdersAndAPasswordFieldSendsNothing() {
        let handOff = Egress.check(["run it with Zorquil Vexmar"], to: .handOff, settings: Self.words)
        #expect(handOff.sent([]) == ["run it with [ITEM_1]"] && handOff.restore == nil && handOff.hiddenCount == 1)
        let back = Egress.check(["run it with Zorquil Vexmar"], to: .handOffThatComesBack, settings: Self.words)
        #expect(back.sent([]) == handOff.sent([]) && back.restore?.restore("[ITEM_1] ran") == "Zorquil Vexmar ran")
        let refused = Egress.check(["run it"], to: .handOff, settings: Self.words, secret: true)
        #expect(refused.sent(["run it"]) == nil && refused.hiddenCount == 0)
    }

    @Test func theNoticeSaysWhatWasHiddenAsThePanelDoes() {
        #expect(Egress.told("Opened Claude Code in Terminal", hidden: 1, language: "en") == "Opened Claude Code in Terminal · 1 item hidden from the AI")
        #expect(Egress.told(nil, hidden: 2, language: "en") == "2 items hidden from the AI")
        #expect(Egress.told("Opened", hidden: 0, language: "en") == "Opened" && Egress.told(nil, hidden: 0, language: "en") == nil)
        #expect(Egress.told("已在终端打开 Claude Code", hidden: 1, language: "zh-Hans") == "已在终端打开 Claude Code · 已对 AI 隐藏 1 项")
    }

    @Test func anAgentPromptLeavesHiddenAndTheNoticeSaysSo() async {
        await withInterfaceLanguage("en") {
            let rig = ESRig(words: ["Zorquil"], app: ESRig.chatApp)
            rig.pick("agent")
            rig.host.type("fix Zorquil now")
            rig.host.press(FakeHost.enter)
            rig.waitUntilSent(to: "terminal")
            let terminal = rig.sinks().entries.filter { $0.sink == "terminal" }.map(\.text)
            #expect(terminal.count == 1 && terminal.first?.hasSuffix("\nfix [ITEM_1] now") == true, "\(terminal)")
            #expect(rig.host.session.notice == rig.composer.messages.openedTerminal + " · 1 item hidden from the AI")

            let plain = ESRig(words: ["Zorquil"], app: ESRig.chatApp)
            plain.pick("agent")
            plain.host.type("fix it now")
            plain.host.press(FakeHost.enter)
            plain.waitUntilSent(to: "terminal")
            #expect(plain.sinks().entries.filter { $0.sink == "terminal" }.map(\.text).first?.hasSuffix("\nfix it now") == true)
            #expect(plain.host.session.notice == plain.composer.messages.openedTerminal)
        }
    }

    @Test func aCustomTerminalCommandHidesItsTextNotItsArguments() async {
        await withInterfaceLanguage("en") {
            let rig = ESRig(words: ["Zorquil"], app: ESRig.editor)
            rig.edit { $0.customCommands.append(CustomCommand(name: "shout", type: .terminal, argv: ["zsh", "-c", "echo Zorquil {input}"])) }
            rig.pick("shout")
            rig.host.type("hello Zorquil")
            rig.host.press(FakeHost.enter)
            rig.waitUntilSent(to: "terminal")
            let terminal = rig.sinks().entries.filter { $0.sink == "terminal" }.map(\.text)
            #expect(terminal == ["zsh\n-c\necho Zorquil hello [ITEM_1]"], "\(terminal)")
            #expect(rig.host.session.notice == rig.composer.messages.ranInTerminal + " · 1 item hidden from the AI")
        }
    }

    @Test func aConversationHandedToTheWebGoesAsSentAndCopyingAsShown() async {
        await withInterfaceLanguage("en") {
            for destination in [ChatHandoff.Destination.claudeWeb, .copy] {
                let rig = ESRig(words: ["Zorquil"], answer: "Here is [ITEM_1] again.", app: ESRig.chatApp)
                rig.edit { $0.questionContinueIn = [destination] }
                rig.pick("question")
                rig.host.type("explain Zorquil")
                rig.send()
                rig.host.press(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
                rig.host.press(AskRowsRig.optionDigit(1))
                rig.waitUntilSent(to: destination == .copy ? "pasteboard" : "opened")
                if destination == .copy {
                    #expect(rig.host.copied.last?.contains("explain Zorquil") == true && rig.host.copied.last?.contains("Here is Zorquil again.") == true)
                    #expect(rig.host.session.notice == Composer.ChatMessages.english.copiedConversation)
                } else {
                    let opened = rig.host.opened.last?.removingPercentEncoding ?? ""
                    #expect(opened.contains("explain [ITEM_1]") && opened.contains("Here is [ITEM_1] again.") && !opened.contains("Zorquil"), "\(opened)")
                    #expect(rig.host.session.notice == "1 item hidden from the AI")
                }
            }
        }
    }

    @Test func autocompleteHidesAPhraseAcrossTheCaretAndPutsItBack() async throws {
        let model = CloudModel { prompt in prompt.contains("[ITEM_1]") ? " about [ITEM_1] soon." : " nowhere." }
        let config = AutocompleteTests.configOn { $0.redaction = Self.words }
        let answer = try await model.converter { config }.autocomplete(Autocomplete.Context(before: "Write Zorquil ", after: "\nVexmar later"), app: nil)
        let prompt = try #require(model.requests.first?.prompt)
        #expect(!prompt.localizedCaseInsensitiveContains("Zorquil") && !prompt.localizedCaseInsensitiveContains("Vexmar"), "\(prompt)")
        #expect(prompt.contains("<before>Write [ITEM_1]</before>"), "\(prompt)")
        #expect(answer.text?.contains("Zorquil") == true && answer.text?.contains("[ITEM_1]") == false, "\(String(describing: answer.text))")
        #expect(answer.before == "Write Zorquil ")
    }
}
