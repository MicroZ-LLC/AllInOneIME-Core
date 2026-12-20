import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsSessionTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    enum Change: String, CaseIterable, Sendable {
        case prefix, queryMinChars, compare
    }

    @Test(arguments: Change.allCases)
    func anApprovalCoversThePrefixAndWhenTheQueryIsAsked(_ change: Change) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let plugin = try world.github(enable: false)
            let issues = try #require(plugin.manifest.completions.first)
            world.switches.enabled = [try #require(CompletionSourceApproval(enabling: issues, of: plugin))]
            let warm = world.field()
            warm.type("#7")
            #expect(warm.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(warm.issuesShown)")

            var manifest = SuggestionsPlugins.githubManifest()
            switch change {
            case .prefix: manifest = manifest.replacingOccurrences(of: ##""prefix": "#""##, with: ##""prefix": "GH-""##)
            case .queryMinChars: manifest = manifest.replacingOccurrences(of: #""queryMinChars": 2"#, with: #""queryMinChars": 1"#)
            case .compare: manifest = manifest.replacingOccurrences(of: #""compare": "prefix""#, with: #""compare": "exact""#)
            }
            #expect(manifest != SuggestionsPlugins.githubManifest())
            let updated = try #require(try SuggestionsPlugins.install(manifest, in: world.folder))
            let changed = try #require(updated.manifest.completions.first)
            world.plugins = [updated]
            let typed = change == .prefix ? "GH-70" : "#70"
            let calls = world.runtime.calls.count
            let field = world.field(app: "com.apple.TextEdit")
            field.type(typed)
            field.idle()
            #expect(field.rows.isEmpty, "\(change) changed: off (\(field.issuesShown))")
            #expect(world.runtime.calls.count == calls, "\(change) changed: nothing sent (\(world.runtime.queries))")
            #expect(world.switches.enabled.first?.holds(for: changed, of: updated) == false, "Settings: enable it again")

            world.switches.enabled = [try #require(CompletionSourceApproval(enabling: changed, of: updated))]
            field.host.send(.configChanged)
            field.type(" " + typed)
            #expect(field.settle { world.runtime.queries.count > 0 }, "enabled again: asked (\(world.runtime.calls.count) calls)")
        }
    }
}

extension SuggestionsSessionTests {
    @Test func anApprovalWithoutTermsHoldsNoMore() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let plugin = try world.github(enable: false)
            let issues = try #require(plugin.manifest.completions.first)
            var approval = try #require(CompletionSourceApproval(enabling: issues, of: plugin))
            approval.terms = nil
            world.switches.enabled = [approval]
            #expect(!approval.holds(for: issues, of: plugin), "Settings: enable it again")
            let lapsed = Locked<[CompletionSourceApproval]>(initialState: [])
            let field = world.field { services in
                services.suggestions.approvalsLapsed = { marked in lapsed.withLock { $0 += marked } }
            }
            field.type("#70")
            field.idle()
            #expect(field.rows.isEmpty, "no rows (\(field.issuesShown))")
            #expect(world.runtime.calls.isEmpty, "nothing sent (\(world.runtime.calls.count) calls, \(world.runtime.queries))")
            #expect(lapsed.withLock { $0 } == [approval], "marked lapsed (\(lapsed.withLock { $0 }))")

            world.switches.enabled = [try #require(CompletionSourceApproval(enabling: issues, of: plugin))]
            field.host.send(.configChanged)
            field.type(" #70")
            #expect(field.settle { world.runtime.queries.count > 0 }, "enabled again: asked (\(world.runtime.calls.count) calls)")
        }
    }
}

extension SuggestionsSessionTests {
    @Test func theCallsCarryTheApprovedHostsAndScript() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#70")
            #expect(field.settle { !world.runtime.loads.isEmpty && !world.runtime.queryCalls.isEmpty }, "\(world.runtime.calls.count) calls")
            let calls = world.runtime.loads + world.runtime.queryCalls
            #expect(calls.allSatisfy { $0.hosts == ["api.github.com"] }, "\(calls.map(\.hosts))")
            let approved = world.switches.enabled.first?.scriptSHA256
            #expect(approved != nil && calls.allSatisfy { $0.scriptSHA256 == approved }, "\(calls.map(\.scriptSHA256))")
        }
    }
}

extension SuggestionsSessionTests {
    enum Gone: String, CaseIterable, Sendable {
        case missing
        case updated
    }

    @Test(arguments: Gone.allCases)
    func anApprovalThatNoLongerHoldsIsKeptMarkedWithItsCache(_ gone: Gone) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let cache = world.folder.appendingPathComponent("cache", isDirectory: true)
            world.cacheFolder = cache
            let plugin = try world.github(enable: false)
            let issues = try #require(plugin.manifest.completions.first)
            let approval = try #require(CompletionSourceApproval(enabling: issues, of: plugin))
            world.switches.enabled = [approval]
            let lapsed = Locked<[CompletionSourceApproval]>(initialState: [])
            func field() -> SuggestionsField {
                world.field(app: "com.apple.TextEdit") { services in
                    services.suggestions.approvalsLapsed = { marked in
                        lapsed.withLock { $0 += marked }
                        var config = Config.default
                        config.completionSources = world.switches.enabled
                        config.markLapsed(marked)
                        world.switches.enabled = config.completionSources
                    }
                }
            }
            let file = cache.appendingPathComponent("github.issues.json")
            let first = field()
            first.type("#7")
            #expect(first.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(first.issuesShown)")
            #expect(first.settle { FileManager.default.fileExists(atPath: file.path) }, "cached")
            #expect(lapsed.withLock { $0 }.isEmpty, "it holds: kept")

            switch gone {
            case .missing: world.plugins = []
            case .updated:
                let script = SuggestionsPlugins.script + "\nfunction extra() { return 1; }\n"
                world.plugins = [try #require(try SuggestionsPlugins.install(SuggestionsPlugins.githubManifest(), script: script, in: world.folder))]
            }
            _ = field()
            SuggestionsStore.disk.sync {}
            if gone == .updated {
                #expect(lapsed.withLock { $0 } == [approval], "\(gone): marked lapsed (\(lapsed.withLock { $0 }))")
                #expect(world.switches.enabled.map(\.lapsed) == [true], "\(gone): kept (\(world.switches.enabled))")
            } else {
                #expect(lapsed.withLock { $0 }.isEmpty && world.switches.enabled == [approval], "\(gone): nothing lapsed")
            }
            #expect(FileManager.default.fileExists(atPath: file.path), "\(gone): its cached list kept")

            world.plugins = [try #require(try SuggestionsPlugins.install(SuggestionsPlugins.githubManifest(), in: world.folder))]
            let calls = world.runtime.calls.count
            let again = field()
            again.type("#7")
            if gone == .updated {
                again.idle()
                #expect(again.rows.isEmpty && world.runtime.calls.count == calls, "\(gone), as it was again: off until enabled again (\(again.issuesShown))")
            } else {
                #expect(again.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(gone), back: on as before (\(again.issuesShown))")
            }
        }
    }
}

extension SuggestionsSessionTests {
    @Test func theDefaultsOfABrokenSettingsFileDeleteNoCachedList() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let cache = world.folder.appendingPathComponent("cache", isDirectory: true)
            world.cacheFolder = cache
            try world.github()
            let issues = ["#7001", "#7002", "#7090", "#7100", "#789"]
            let file = cache.appendingPathComponent("github.issues.json")
            let first = world.field()
            first.type("#7")
            #expect(first.waitForIssues(issues), "\(first.issuesShown)")
            #expect(first.settle { FileManager.default.fileExists(atPath: file.path) }, "cached")
            let loads = world.runtime.loads.count

            let users = world.switches
            world.switches = Config.default.suggestionsSettings()
            let broken = world.field { $0.suggestions.settingsValid = { false } }
            broken.host.send(.configChanged)
            SuggestionsStore.disk.sync {}
            #expect(FileManager.default.fileExists(atPath: file.path), "the defaults deleted the cached list")

            world.switches = users
            let again = world.field()
            again.type("#7")
            #expect(again.waitForIssues(issues), "\(again.issuesShown)")
            #expect(world.runtime.loads.count == loads, "forgotten meanwhile: loaded again (\(world.runtime.loads.count))")
            world.disable("github", "issues")
            again.host.send(.configChanged)
            SuggestionsStore.disk.sync {}
            #expect(again.settle { !FileManager.default.fileExists(atPath: file.path) }, "disabled: its cached list deleted")
        }
    }
}

extension SuggestionsSessionTests {
    @Test func theCachedListIsReadOffTheSessionsThread() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let cache = world.folder.appendingPathComponent("cache", isDirectory: true)
            world.cacheFolder = cache
            try world.github()
            world.runtime.holdLoads = true
            var cached = SuggestionsStore.Source()
            cached.list = CompletionItems([SuggestionsItems.issue(7001, "From the cache")])
            cached.loadedAt = world.clock.now
            SuggestionsStore.write(cached, of: CompletionSourceKey(plugin: "github", source: "issues"), in: cache)
            SuggestionsStore.disk.sync {}

            let busy = DispatchSemaphore(value: 0)
            SuggestionsStore.disk.async { _ = busy.wait(timeout: .now() + 3) }
            let clock = ContinuousClock()
            var field: SuggestionsField?
            let took = clock.measure {
                field = world.field()
                field?.type("#7")
            }
            busy.signal()
            let typed = try #require(field)
            #expect(took < .milliseconds(500), "the focus and the keys waited for the disk: \(took)")
            #expect(typed.waitForIssues(["#7001"]), "the cached list, once read: \(typed.issuesShown)")
            #expect(world.runtime.loads.isEmpty, "fresh enough: no load (\(world.runtime.loads.count))")
            world.runtime.releaseAll()
        }
    }
}

extension SuggestionsSessionTests {
    @Test(arguments: [("com.apple.Terminal", true), (SuggestionsApps.vsCode, false)])
    func tabInATerminalOrCodeEditorPutsInTheChosenRowsMatch(_ app: String, _ terminal: Bool) async throws {
        try await inEnglish {
            let items = [100, 101, 102, 103, 104, 1999].map { SuggestionsItems.issue($0, "Issue \($0)") }
            let world = SuggestionsWorld()
            try world.github(items: items)
            let field = world.field(app: app, terminal: terminal)
            field.type("#1")
            #expect(field.waitForIssues(["#100", "#101", "#102", "#103", "#104"]), "\(app): \(field.issuesShown)")
            #expect(field.press(SuggestionKeys.tab), "\(app): Tab is ours")
            #expect(field.document == "#100", "\(app): \(field.document)")

            let other = SuggestionsWorld()
            try other.github(items: items)
            let next = other.field(app: app, terminal: terminal)
            next.type("#1")
            #expect(next.waitForIssues(["#100", "#101", "#102", "#103", "#104"]), "\(app): \(next.issuesShown)")
            #expect(next.press(SuggestionKeys.down) && next.press(SuggestionKeys.tab))
            #expect(next.document == "#101", "\(app): \(next.document)")
            #expect(!next.press(SuggestionKeys.tab), "\(app): no rows, its Tab")
        }
    }
}

extension SuggestionsSessionTests {
    @discardableResult
    func pressAsTheMacDoes(_ key: KeyEvent, in field: SuggestionsField) -> Bool {
        pressAsTheMac(key, in: field).askedText
    }

    @discardableResult
    func pressAsTheMac(_ key: KeyEvent, in field: SuggestionsField, passwordField: Bool? = false) -> (askedText: Bool, askedPassword: Bool) {
        var (askedText, askedPassword) = (false, false)
        (field.host.passwordField, field.host.cannotTellPasswordField) = (passwordField == true, passwordField == nil)
        var context = FieldContext(field: FieldInfo(app: field.host.app, terminal: field.host.terminal))
        let all = field.host.context
        while true {
            let missing = field.host.session.fieldWants(for: key, given: context).subtracting(context.read)
            if missing.isEmpty { break }
            if missing.contains(.text) { askedText = true }
            if missing.contains(.secure) { context.secure = all.secure }
            if missing.contains(.selectedRange) { context.selectedRange = all.selectedRange }
            if missing.contains(.beforeCaret) { context.beforeCaret = all.beforeCaret }
            if missing.contains(.selection) { context.selection = all.selection }
            if missing.contains(.text) { context.text = all.text }
            if missing.contains(.passwordField) {
                askedPassword = true
                context.field?.secure = passwordField == true
                context.passwordFieldUnknown = passwordField == nil
            }
            context.read.formUnion(missing)
        }
        let took = field.host.press(key, with: context)
        if !took, key.key == .character || key.key == .space, let typed = key.printableText { field.host.document += typed }
        field.noteTimers()
        return (askedText, askedPassword)
    }

    @discardableResult
    func typeAsTheMac(_ text: String, into field: SuggestionsField, passwordField: Bool?) -> Int {
        text.filter { pressAsTheMac(SuggestionKeys.key($0), in: field, passwordField: passwordField).askedPassword }.count
    }

    @Test func aPasswordFieldAccessibilityTellsHasNoRowsAndSendsNothing() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            #expect(typeAsTheMac("#70", into: field, passwordField: true) == 1, "asked once")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
            #expect(world.runtime.queries.isEmpty, "nothing typed is queried (\(world.runtime.queries))")

            field.host.focus()
            field.host.document = ""
            #expect(typeAsTheMac("#7", into: field, passwordField: false) == 1, "asked again")
            #expect(field.waitForIssues(SuggestionsSwitchesAcceptanceTests.allRows), "\(field.issuesShown)")
            #expect(typeAsTheMac("0", into: field, passwordField: false) == 0, "once a field")
        }
    }

    @Test func rowsShowWhereAccessibilityCantTell() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            #expect(typeAsTheMac("#7", into: field, passwordField: nil) == 1, "asked once")
            #expect(field.waitForIssues(SuggestionsSwitchesAcceptanceTests.allRows), "\(field.issuesShown)")
            #expect(typeAsTheMac("0", into: field, passwordField: nil) == 0, "once a field")
        }
    }

    @Test func codeInAPasswordFieldShowsNoRows() async throws {
        try await inEnglish {
            for password in [true, false] {
                let world = SuggestionsWorld()
                world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
                let field = world.field()
                #expect(typeAsTheMac("de", into: field, passwordField: password) == 0, "no rows may show: nothing asked")
                field.tapShift()
                #expect(field.host.composer.coding, "a tap of Shift: Code")
                #expect(!pressAsTheMac(SuggestionKeys.key("f"), in: field, passwordField: password).askedPassword, "told with the focus")
                field.pause(1)
                if password {
                    #expect(field.rows.isEmpty, "\(field.rows.map(\.text))")
                    #expect(field.host.fieldReads == 0, "its words never read: \(field.host.fieldReads)")
                } else {
                    #expect(field.rows.contains { $0.text.hasPrefix("def") }, "\(field.rows.map(\.text))")
                }
            }
        }
    }

    @discardableResult
    func typeAsTheMacDoes(_ text: String, into field: SuggestionsField) -> Int {
        text.filter { pressAsTheMacDoes(SuggestionKeys.key($0), in: field) }.count
    }

    @Test func codeReadsTheFieldOncePerPause() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.addCode("example", packs: [Self.pack])
            let field = world.codeField()
            let reads = typeAsTheMacDoes("total_amount = total_amount + to", into: field)
            #expect(reads == 0, "a key asked for the field's text \(reads) times")
            #expect(field.host.fieldReads == 0, "no pause yet: \(field.host.fieldReads) reads")
            field.pause(1)
            #expect(field.host.fieldReads == 1, "one read after the pause: \(field.host.fieldReads)")
            #expect(field.settle { field.rows.contains { $0.text == "total_amount" } }, "the field's words: \(field.rows.map(\.text))")
            field.pause(1)
            #expect(field.host.fieldReads == 1, "no typing, no read: \(field.host.fieldReads)")
        }
    }

    enum NoRows: String, CaseIterable, Sendable {
        case masterOff, appOff, remoteDesktop, virtualMachine, sshClient, launcher
    }

    @Test(arguments: NoRows.allCases)
    func codeReadsNothingOfTheFieldWhereNoRowsMayShow(_ place: NoRows) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.addCode("example", packs: [Self.pack])
            var app = SuggestionsApps.editor
            switch place {
            case .masterOff: world.switches.master = false
            case .appOff: world.switches.apps[SuggestionsApps.editor] = false
            case .remoteDesktop: app = SuggestionsApps.remoteDesktop
            case .virtualMachine: app = SuggestionsApps.virtualMachine
            case .sshClient: app = SuggestionsApps.sshClient
            case .launcher: app = "com.raycast.macos"
            }
            let field = world.codeField(app: app)
            #expect(field.host.composer.coding, "\(place): Code")
            let reads = typeAsTheMacDoes("total_amount = total_amount + to", into: field)
            field.pause(1)
            #expect(reads == 0 && field.host.fieldReads == 0, "\(place): \(reads) keys asked, \(field.host.fieldReads) reads")
            #expect(field.rows.isEmpty, "\(place): \(field.rows.map(\.text))")
        }
    }

    @Test func aSnippetIsIndentedAsTheLineIsWhenItGoesIn() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = world.codeField()
            field.host.document = "def main():\n    "
            #expect(typeAsTheMacDoes("tr", into: field) == 0)
            #expect(field.settle { field.rows.first?.comment.contains("try/except") == true }, "\(field.rows.map(\.comment))")
            #expect(field.host.fieldReads == 0, "no pause")
            #expect(pressAsTheMacDoes(SuggestionKeys.tab, in: field), "Tab asked for the line it goes into")
            #expect(field.document == "def main():\n    try:\n        \n    except Exception as e:\n        print(e)",
                    "\(field.document.debugDescription)")
            field.host.document = "x = "
            typeAsTheMacDoes(" pri", into: field)
            #expect(field.settle { field.rows.first?.text == "print" }, "\(field.rows.map(\.text))")
            #expect(!pressAsTheMacDoes(SuggestionKeys.tab, in: field), "a keyword: nothing read")
        }
    }

    static let pack = CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: ["compute_total", "const"],
                                         snippets: [])
}

extension SuggestionsSessionTests {
    @Test func fnHeldTogglesNothingAndATapStillSwitches() async {
        await inEnglish {
            let world = SuggestionsWorld()
            let field = world.field()
            let language = field.host.composer.inputLanguage
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift, .function],
                                                timestamp: world.clock.timestamp))
            field.noteTimers()
            world.clock.advance(0.1)
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.function], timestamp: world.clock.timestamp))
            #expect(field.host.composer.inputLanguage != language, "fn and a tap of Shift: the next input language")
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift, .function],
                                                timestamp: world.clock.timestamp))
            field.noteTimers()
            world.clock.advance(1.2)
            field.fireTimers()
            #expect(!world.translateAsYouType, "fn and Shift held: nothing turned on")
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.function], timestamp: world.clock.timestamp))
        }
    }

    @Test func aReleaseMissedTogglesNothing() async {
        await inEnglish {
            let world = SuggestionsWorld()
            let held = Locked(initialState: true)
            let field = world.field { $0.suggestions.shiftHeld = { held.withLock { $0 } } }
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
            field.noteTimers()
            held.withLock { $0 = false }
            world.clock.advance(1.2)
            field.fireTimers()
            #expect(!world.translateAsYouType, "Shift no longer down: nothing turned on")
            held.withLock { $0 = true }
            field.holdShift()
            #expect(world.translateAsYouType, "held: on")
        }
    }

    @Test func aLongPressBackInAFieldLeftWithShiftDownCounts() async {
        await inEnglish {
            let world = SuggestionsWorld()
            let (first, next) = (world.field(), world.field())
            first.host.focus()
            first.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
            first.press(SuggestionKeys.shiftTab)
            first.host.send(.blur)
            next.host.focus()
            next.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: world.clock.timestamp))
            next.host.send(.blur)
            first.host.focus()
            first.holdShift()
            #expect(world.translateAsYouType, "the first press: on")
        }
    }

    @Test func anotherAppActiveEndsTheLongPress() async {
        await inEnglish {
            let world = SuggestionsWorld()
            let field = world.field()
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
            field.noteTimers()
            world.clock.advance(0.6)
            field.fireTimers()
            _ = field.host.session.otherAppActivated()
            world.clock.advance(0.6)
            field.fireTimers()
            #expect(!world.translateAsYouType, "another app active: nothing turned on")
            field.holdShift()
            #expect(world.translateAsYouType, "the next press: on")
        }
    }

    @Test func shiftDownAsAFieldTakesTheFocusStartsNoLongPress() async {
        await inEnglish {
            let world = SuggestionsWorld()
            let down = Locked(initialState: false)
            let field = world.field { $0.suggestions.shiftDown = { down.withLock { $0 } } }
            field.host.send(.blur)
            down.withLock { $0 = true }
            field.host.focus()
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
            field.noteTimers()
            world.clock.advance(1.2)
            field.fireTimers()
            #expect(!world.translateAsYouType, "Shift down before the focus came: nothing turned on")
            field.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: world.clock.timestamp))
            down.withLock { $0 = false }
            field.holdShift()
            #expect(world.translateAsYouType, "pressed again: on")
        }
    }
}

extension SuggestionsSessionTests {
    @Test func whereNoRowsMayShowAKeyAsksNothingOfThePointer() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let (asked, clicked) = (Locked(initialState: 0), Locked(initialState: false))
            let field = world.field { $0.buttonUsedWithin = { _ in false }; $0.pointerUsedWithin = { _ in asked.withLock { $0 += 1 }; return clicked.withLock { $0 } } }
            field.type("See #7")
            field.idle()
            #expect(asked.withLock { $0 } == 0 && field.rows.isEmpty, "\(asked.withLock { $0 }) asked, \(field.rows.map(\.text))")
            let github = try world.github()
            field.host.send(.configChanged)
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "the token typed before: \(field.issuesShown)")

            world.disable(github.name, "issues")
            field.host.send(.configChanged)
            field.type(" #7")
            clicked.withLock { $0 = true }
            world.enable(github, "issues")
            field.host.send(.configChanged)
            field.type("0")
            clicked.withLock { $0 = false }
            field.idle()
            #expect(field.issuesShown.isEmpty, "a click since the token started: \(field.issuesShown)")
            field.type(" #70")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "the next word's: \(field.issuesShown)")
        }
    }

    @Test func aGhostTakenWithTabIsFollowedAsTypedText() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.aws()
            world.config.autocomplete = true
            world.config.provider = .apple
            let model = SuggestionsGhostModel(answer: "2 is the prod account.")
            let uptime = Locked<TimeInterval>(initialState: 1000)
            let field = world.field { services in
                services.converter = Converter(loadConfig: { world.config }, appleModel: model)
                services.uptime = { uptime.withLock { $0 } }
                services.autocomplete = AutocompleteStore()
            }
            field.type("Account 12345678901")
            uptime.withLock { $0 += 0.4 }
            field.host.fireTimers()
            #expect(field.settle(timeout: 5) { field.host.ghost != nil }, "the gray text: \(String(describing: field.host.ghost))")
            uptime.withLock { $0 += 1 }
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "Account 123456789012 is the prod account.", "\(field.document)")
            field.type("2")
            field.idle()
            #expect(field.rows.isEmpty, "after the gray text: \(field.rows.map(\.text))")
        }
    }
}
