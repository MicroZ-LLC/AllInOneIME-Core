import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SystemSettingsRowAcceptanceTests {
    static let editor = "com.example.editor"
    static let systemID = "com.apple.systempreferences"

    static func app(_ name: String) -> SearchResult {
        var result = SearchResult(name: name, path: "/Applications/\(name).app")
        result.bundleID = "com.example.\(name.filter(\.isLetter).lowercased())"
        return result
    }

    static func usage(_ names: String...) -> CommandUsage {
        var usage = CommandUsage()
        for name in names { for _ in 0..<20 { usage.record(name, in: editor) } }
        return usage
    }

    static func onPC<T>(_ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.terms = .windows
        return try Platform.$override.withValue(platform, operation: body)
    }

    func host(custom: [String] = [], usage: CommandUsage = CommandUsage(), instant: [SearchResult] = [], noAI: Bool = false,
              chinese: Bool = false) -> FakeHost {
        let engine = FakeEngine()
        var config = Config.default
        config.uiLanguage = "en"
        config.customCommands = custom.map { CustomCommand(name: $0, type: .prompt, prompt: "x") }
        if noAI { config.changeProfile(for: Self.editor) { $0.noAI = true } }
        let settings = config
        var services = SessionServices(loadSettings: { settings })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.instantResults = { _, _ in instant }
        services.loadCommandUsage = { usage }
        let host = FakeHost(services: services)
        host.app = Self.editor
        host.document = "hello\n"
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    func isSystemSettings(_ action: OneAt.Action?) -> Bool {
        guard case let .open(result) = action else { return false }
        return result.bundleID == Self.systemID && result.path.hasSuffix("/System Settings.app")
    }

    func commandsForNothingTyped(_ host: FakeHost, noAI: Bool = false) -> [OneAt.Action] {
        Command.palette("", in: host.composer.commands, usage: host.composer.commandUsage, app: Self.editor, limit: .max)
            .filter { !noAI || !$0.usesAI }.map(OneAt.Action.command)
    }

    func expectSystemSettingsInOurPlace(_ rows: [OneAt.Action], commands: [OneAt.Action], _ note: String,
                                        sourceLocation: SourceLocation = #_sourceLocation) throws {
        let place = try #require(commands.firstIndex(of: .command(.settings)), sourceLocation: sourceLocation)
        #expect(rows.count == commands.count, "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
        #expect(rows.indices.contains(place) && isSystemSettings(rows[place]), "\(note): \(rows.map(\.id))",
                sourceLocation: sourceLocation)
        #expect(rows.filter { !isSystemSettings($0) } == commands.filter { $0 != .command(.settings) },
                "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
    }

    func expectPinned(_ host: FakeHost, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let rows = host.composer.oneAtRows
        #expect(isSystemSettings(rows.first), "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
        #expect(rows.count > 1 && rows[1] == .command(.settings), "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
        #expect(rows.filter(isSystemSettings).count == 1, "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
        #expect(rows.filter { $0 == .command(.settings) }.count == 1, "\(note)", sourceLocation: sourceLocation)
        #expect(host.composer.oneAtHighlighted == 0, "\(note)", sourceLocation: sourceLocation)
    }

    func expectNoSystemSettings(_ host: FakeHost, first: OneAt.Action, _ note: String,
                                sourceLocation: SourceLocation = #_sourceLocation) {
        let rows = host.composer.oneAtRows
        #expect(rows.first == first, "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
        #expect(!rows.contains(where: isSystemSettings), "\(note): \(rows.map(\.id))", sourceLocation: sourceLocation)
    }

    func expectOnlySystemSettingsOpened(_ host: FakeHost, document: String = "hello\n", _ note: String,
                                        sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.opened.count == 1 && host.opened.first?.hasSuffix("/System Settings.app") == true,
                "\(note): \(host.opened)", sourceLocation: sourceLocation)
        #expect(host.settingsOpened.isEmpty, "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        expectNothingLeft(host, document: document, note, sourceLocation: sourceLocation)
    }

    func expectOnlyOurSettingsOpened(_ host: FakeHost, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.settingsOpened == [nil], "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        #expect(host.opened.isEmpty, "\(note): \(host.opened)", sourceLocation: sourceLocation)
        expectNothingLeft(host, document: "hello\n", note, sourceLocation: sourceLocation)
    }

    func expectNothingLeft(_ host: FakeHost, document: String, _ note: String, sourceLocation: SourceLocation) {
        #expect(host.document == document, "\(note): \(host.document)", sourceLocation: sourceLocation)
        #expect(host.marked == "" && host.composer.draft == "" && !host.composer.isComposing, "\(note): \(host.composer.draft)",
                sourceLocation: sourceLocation)
        #expect(host.panel == nil, "\(note)", sourceLocation: sourceLocation)
    }

    enum Way: CaseIterable {
        case enter, tab, click, optionNumber
    }

    static func optionNumber(_ place: Int) -> KeyEvent {
        let codes: [UInt16] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A]
        let characters = ["¡", "™", "£", "¢", "∞", "§", "¶"]
        return KeyEvent(keyCode: codes[place], characters: characters[place], charactersIgnoringModifiers: String(place + 1),
                        modifiers: .option)
    }

    func take(_ row: Int, _ way: Way, in host: FakeHost) {
        while host.composer.oneAtHighlighted < row { host.press(FakeHost.down) }
        let visible = row - host.composer.oneAtFirstVisible
        switch way {
        case .enter: host.press(FakeHost.enter)
        case .tab: host.press(FakeHost.tab)
        case .click: host.send(.pick(visible))
        case .optionNumber: host.press(Self.optionNumber(visible))
        }
    }

    @Test func theBareListHasSystemSettingsWhereOurCommandWas() async throws {
        try await withInterfaceLanguage("en") {
            for (note, usage) in [("unused", CommandUsage()), ("settings used", Self.usage("settings")),
                                  ("others used", Self.usage("note", "stats"))] {
                for noAI in [false, true] {
                    let host = host(custom: ["alpha"], usage: usage, noAI: noAI)
                    host.type("@")
                    try expectSystemSettingsInOurPlace(host.composer.oneAtRows, commands: commandsForNothingTyped(host, noAI: noAI),
                                                       "\(note), noAI \(noAI)")
                }
            }
        }
    }

    @Test func theBareListsRowSaysOpenSystemSettingsAndNoneIsNamedForOurs() async throws {
        try await withInterfaceLanguage("en") {
            let host = host(usage: Self.usage("settings"))
            host.type("@")
            let first = try #require(host.panel?.rows.first)
            #expect(first.text == "Open System Settings")
            var texts: [String] = []
            for _ in host.composer.oneAtRows {
                let panel = try #require(host.panel)
                texts.append(panel.rows[try #require(panel.highlighted)].text)
                host.press(FakeHost.down)
            }
            #expect(texts.filter { $0 == "Open System Settings" }.count == 1, "\(texts)")
            #expect(!texts.contains("settings") && !texts.contains("AllInOneIME Settings"), "\(texts)")
        }
    }

    @Test(arguments: Way.allCases)
    func everyWayToTakeTheBareListsRowOpensSystemSettings(_ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for usage in [CommandUsage(), Self.usage("settings")] {
                let host = host(usage: usage)
                host.type("@")
                let row = try #require(host.composer.oneAtRows.firstIndex(where: isSystemSettings))
                take(row, way, in: host)
                expectOnlySystemSettingsOpened(host, "\(way), row \(row)")
            }
        }
    }

    @Test func theBareListInChineseModeOpensSystemSettingsToo() async throws {
        try await withInterfaceLanguage("en") {
            let host = host(usage: Self.usage("settings"), chinese: true)
            host.type("@")
            #expect(isSystemSettings(host.composer.oneAtRows.first))
            host.press(FakeHost.enter)
            expectOnlySystemSettingsOpened(host, "chinese")
        }
    }

    @Test func deletingWhatWasTypedBringsTheBareListsRowBack() async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            host.type("@s")
            #expect(host.composer.oneAtRows.first == .command(.settings))
            host.press(KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}"))
            #expect(host.composer.draft == "@")
            try expectSystemSettingsInOurPlace(host.composer.oneAtRows, commands: commandsForNothingTyped(host), "deleted")
        }
    }

    @Test func theBareListOverASelectionWithoutAIHasSystemSettingsToo() async throws {
        try await withInterfaceLanguage("en") {
            let host = host(noAI: true)
            host.document = "hello there"
            host.selection = 0..<5
            host.press(FakeHost.at)
            #expect(host.composer.selection?.text == "hello")
            try expectSystemSettingsInOurPlace(host.composer.oneAtRows, commands: commandsForNothingTyped(host, noAI: true), "selection")
            let row = try #require(host.composer.oneAtRows.firstIndex { isSystemSettings($0) || $0 == .command(.settings) })
            take(row, .enter, in: host)
            expectOnlySystemSettingsOpened(host, document: "hello there", "selection")
        }
    }

    @Test(arguments: ["set", "sett", "setti", "settin", "SET", "Sett"])
    func fromThreeLettersSystemSettingsIsFirstAndOursSecond(_ typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let listed = host(instant: [Self.app("Setapp")])
            listed.type("@" + typed)
            expectPinned(listed, typed)
            let texts = try #require(listed.panel).rows.map(\.text)
            #expect(texts.prefix(2) == ["Open System Settings", "AllInOneIME Settings"], "\(texts)")

            for way in Way.allCases {
                let first = host()
                first.type("@" + typed)
                take(0, way, in: first)
                expectOnlySystemSettingsOpened(first, "\(typed) \(way)")

                let second = host()
                second.type("@" + typed)
                take(1, way, in: second)
                expectOnlyOurSettingsOpened(second, "\(typed) \(way) second")
            }
        }
    }

    @Test func threeLettersInChineseModePinToo() async {
        await withInterfaceLanguage("en") {
            let host = host(chinese: true)
            host.type("@set")
            #expect(host.composer.engineState.isComposing)
            expectPinned(host, "chinese")
            host.press(FakeHost.enter)
            expectOnlySystemSettingsOpened(host, "chinese")
        }
    }

    @Test(arguments: ["s", "se"])
    func fewerLettersPinNothing(_ typed: String) async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@" + typed)
            expectNoSystemSettings(host, first: .command(.settings), typed)
            host.press(FakeHost.enter)
            expectOnlyOurSettingsOpened(host, typed)
        }
    }

    @Test func aCommandOfTheUsersThatIsFirstStaysFirst() async throws {
        try await withInterfaceLanguage("en") {
            for (name, typed, usage) in [("set", "set", CommandUsage()), ("setup", "set", Self.usage("setup"))] {
                let host = host(custom: [name], usage: usage)
                host.type("@" + typed)
                let own = try #require(host.composer.commands.first { $0.name == name })
                expectNoSystemSettings(host, first: .command(own), name)
                #expect(host.composer.oneAtRows.dropFirst().first == .command(.settings), "\(host.composer.oneAtRows.map(\.id))")
            }
        }
    }

    @Test func aCommandOfTheUsersThatIsNotFirstFollowsBothSettings() async throws {
        try await withInterfaceLanguage("en") {
            let host = host(custom: ["setup"])
            host.type("@set")
            expectPinned(host, "setup unused")
            let own = try #require(host.composer.commands.first { $0.name == "setup" })
            #expect(host.composer.oneAtRows.dropFirst(2).first == .command(own), "\(host.composer.oneAtRows.map(\.id))")
        }
    }

    @Test func anAppThatIsFirstStaysFirst() {
        let app = Self.app("System Setter")
        let rows = OneAt.actions(OneAt.Input(text: "system set", commands: Command.builtins, mainLanguage: .english,
                                             instant: { _ in [app] }))
        #expect(rows.first == .open(app), "\(rows.map(\.id))")
        #expect(!rows.contains(where: isSystemSettings), "\(rows.map(\.id))")
    }

    @Test func aDeviceThatIsNotAMacKeepsOurCommand() async {
        await withInterfaceLanguage("en") {
            Self.onPC {
                let bare = host()
                bare.type("@")
                #expect(bare.composer.oneAtRows == commandsForNothingTyped(bare), "\(bare.composer.oneAtRows.map(\.id))")
                #expect(bare.composer.oneAtRows.contains(.command(.settings)))

                for typed in ["", "set", "settings"] {
                    let host = host(usage: Self.usage("settings"))
                    host.type("@" + typed)
                    expectNoSystemSettings(host, first: .command(.settings), typed)
                    host.press(FakeHost.enter)
                    expectOnlyOurSettingsOpened(host, typed)
                }
            }
        }
    }
}
