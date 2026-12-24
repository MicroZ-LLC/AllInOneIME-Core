import Foundation
import Testing
@testable import AllInOneIMECore

private let issue36At = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)

private func bundleSnippet(_ name: String, alias: String? = nil, _ text: String) -> BundleSnippet {
    BundleSnippet(bundle: "team", name: name, alias: alias, text: text)
}

private func sent(_ text: String, _ catalog: [Command], outputs: [String] = []) -> String {
    CommandPlan.make(text, commands: catalog).fillingSnippets(SnippetValues()).plan.input(outputs: outputs)
}

private func issue36Field(_ snippets: [BundleSnippet], custom: [CustomCommand] = []) -> Composer {
    let c = Composer(engine: FakeEngine(), voiceEnabled: false, actionKey: .enter)
    c.commands = Command.catalog(custom, snippets: snippets)
    c.inputLanguages = [.chinese, .english]
    c.setInputMode(.english)
    return c
}

private func issue36Type(_ text: String, _ c: Composer) {
    for ch in text {
        let event = ch == "@" ? issue36At : ch == " " ? spaceKey
            : KeyEvent(keyCode: 0, characters: String(ch), modifiers: ch.isUppercase ? .shift : [])
        _ = c.handleKeyDown(event)
    }
}

private func issue36Starts(_ effects: [Composer.Effect]) -> [(Command, String)] {
    effects.compactMap { if case let .startCommand(command, input, _) = $0 { return (command, input) } else { return nil } }
}

@Suite struct Issue36Tests {
    let addr = bundleSnippet("addr", "9 Elm Rd")
    let addr2 = bundleSnippet("addr2", "1 Main St")

    @Test func aSnippetWithADigitInItsNameIsFilledIn() {
        let catalog = Command.catalog([], snippets: [addr, addr2])
        #expect(catalog.contains { $0.name == "addr2" && $0.kind == .snippet })
        #expect(sent("把地址 @addr 翻译", catalog) == "把地址 9 Elm Rd 翻译")
        let plan = CommandPlan.make("把地址 @addr2 翻译", commands: catalog)
        #expect(plan.inner.map(\.command.name) == ["addr2"], "\(plan)")
        #expect(sent("把地址 @addr2 翻译", catalog) == "把地址 1 Main St 翻译")
        #expect(sent("寄到 @addr2。", catalog) == "寄到 1 Main St。")
        #expect(sent("寄到 @addr2", catalog) == "寄到 1 Main St")
        #expect(sent("@Addr2, please", catalog) == "1 Main St, please")
        #expect(sent("mail a@addr2 now", catalog) == "mail a@addr2 now")
        #expect(sent("寄到 @addr23 吧", catalog) == "寄到 @addr23 吧")
    }

    @Test func anAliasWithADigitInItIsFilledIn() {
        let sig = BundleSnippet(bundle: "team", name: "sig", alias: "sig2", text: "Team Wei")
        let mine = CustomCommand(name: "sig", type: .snippet, text: "Wei")
        let catalog = Command.catalog([mine], snippets: [sig])
        #expect(catalog.contains { $0.name == "sig2" && $0.bundle == "team" }, "\(catalog.map(\.name))")
        #expect(sent("署名用 @sig 吧", catalog) == "署名用 Wei 吧")
        #expect(sent("署名用 @sig2 吧", catalog) == "署名用 Team Wei 吧")
    }

    @Test func aSnippetWithADigitInItsNameAfterAnInnerCommandIsFilledIn() {
        let stock = CustomCommand(name: "stock", type: .run, argv: ["stock", "{input}"])
        let catalog = Command.catalog([stock], snippets: [addr, addr2])
        func inner(_ text: String) -> [String] {
            CommandPlan.make(text, commands: catalog).inner.map { "@\($0.command.name) \($0.argument)" }
        }
        #expect(inner("总结 @stock AAPL TSLA @addr 附近的店") == ["@stock AAPL TSLA", "@addr "])
        #expect(sent("总结 @stock AAPL TSLA @addr 附近的店", catalog, outputs: ["X"]) == "总结 X 9 Elm Rd 附近的店")
        #expect(inner("总结 @stock AAPL TSLA @addr2 附近的店") == ["@stock AAPL TSLA", "@addr2 "])
        #expect(sent("总结 @stock AAPL TSLA @addr2 附近的店", catalog, outputs: ["X"]) == "总结 X 1 Main St 附近的店")
    }

    @Test func theQuestionReceivesTheSnippetsText() throws {
        let c = issue36Field([addr, addr2])
        issue36Type("@question 把地址 @addr 翻译", c)
        let control = try #require(issue36Starts(c.handleKeyDown(enterKey).effects).first)
        #expect(control.0 == .question && control.1 == "把地址 9 Elm Rd 翻译", "\(control)")

        let d = issue36Field([addr, addr2])
        issue36Type("@question 把地址 @addr2 翻译", d)
        #expect(d.draft == "@question 把地址 @addr2 翻译", "\(d.draft)")
        let effects = d.handleKeyDown(enterKey).effects
        let started = try #require(issue36Starts(effects).first, "\(effects)")
        #expect(started.0 == .question, "\(effects)")
        #expect(started.1 == "把地址 1 Main St 翻译", "\(effects)")
        #expect(effects.contains(.commandUsed("addr2")), "\(effects)")
    }
}
