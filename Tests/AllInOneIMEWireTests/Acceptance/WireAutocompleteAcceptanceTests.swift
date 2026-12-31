import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct WireAutocompleteAcceptanceTests {
    typealias App = WireAutocompleteApp

    func withASum() throws -> App {
        let app = try App()
        try app.type("3+5=")
        app.pass(0.1)
        #expect(app.ghost == "8" && app.panels == [true], "\(app.pushes)")
        return app
    }

    @Test func aSuggestionIsShownOnlyOnceTheFieldWasSeenToHoldTheText() throws {
        let app = try App()
        try app.type("3+5=")
        #expect(app.before == "3+5=" && app.ghost == nil && app.panels.isEmpty && app.reads.isEmpty)
        app.pass(0.1)
        #expect(app.reads.count == 1 && app.ghost == "8" && app.panels == [true], "\(app.pushes)")
        #expect(app.commits.isEmpty && app.host.ghosts == ["8"])
    }

    @Test(arguments: 1...3)
    func anAppThatTakesTheCharacterLateIsAskedAgain(reads: Int) throws {
        let app = try App()
        try app.type("3+5")
        app.readsBeforeAKeyArrives = reads
        try app.type("=")
        app.pass(1)
        #expect(app.reads.count == reads + 1 && app.ghost == "8" && app.panels == [true], "\(app.reads.count) reads")
    }

    @Test func anAppThatNeverTakesTheCharacterIsAskedOnlyAFewTimes() throws {
        let app = try App()
        try app.type("3+5")
        app.dropsKeys = true
        try app.type("=")
        app.pass(30)
        #expect((2...10).contains(app.reads.count) && app.ghost == nil && app.panels.isEmpty, "\(app.reads.count) reads")
        #expect(try !app.pressTab() && app.commits.isEmpty, "Tab is the app's")
    }

    @Test func aFieldThatHoldsSomethingElseShowsNothing() throws {
        let app = try App()
        try app.type("3+5=")
        app.before = "Dear all,"
        app.pass(1)
        #expect(app.ghost == nil && app.panels.isEmpty && app.commits.isEmpty)
        #expect(try !app.pressTab() && app.commits.isEmpty)
    }

    @Test func tabsTextIsACommitAndControlZIsTheApps() throws {
        let app = try withASum()
        #expect(try app.pressTab())
        #expect(app.commits == ["8"] && app.before == "3+5=8" && app.ghost == nil && app.panels == [true, false])
        app.pass(0.5)
        #expect(try !app.press(App.undo) && app.commits == ["8"])
    }

    @Test func escapeRemovesItAndTheNextTabIsTheApps() throws {
        let app = try withASum()
        app.pass(0.5)
        #expect(try app.press(App.escape) && app.ghost == nil && app.panels == [true, false])
        #expect(try !app.pressTab() && app.commits.isEmpty && app.before == "3+5=")
    }

    @Test(arguments: [false, true])
    func typingTheAnswerRemovesIt(beforeItIsShown: Bool) throws {
        let app = beforeItIsShown ? try App() : try withASum()
        if beforeItIsShown {
            try app.type("3+5=")
            try app.press(App.key("8"))
        } else {
            try app.type("8")
        }
        app.pass(1)
        #expect(app.ghost == nil && !app.panelShown && app.before == "3+5=8", "\(app.pushes)")
        #expect(app.panels == (beforeItIsShown ? [] : [true, false]))
        #expect(try !app.pressTab() && app.commits.isEmpty)
    }

    @Test func aCaretThatMovedAwayRemovesItAndOneThatStayedDoesNot() throws {
        let app = try withASum()
        try app.reportCaret()
        app.pass(1)
        #expect(app.ghost == "8" && app.panels == [true])
        (app.before, app.after) = ("3+", "5=")
        try app.reportCaret()
        app.pass(1)
        #expect(app.ghost == nil && app.panels == [true, false], "\(app.pushes)")
        #expect(try !app.pressTab() && app.commits.isEmpty)
    }

    @Test func aTabInAnotherPlaceIsTheApps() throws {
        let app = try withASum()
        (app.before, app.after) = ("3+", "5=")
        #expect(try !app.pressTab() && app.commits.isEmpty && app.ghost == nil && app.panels == [true, false])
    }

    @Test func leavingTheFieldRemovesIt() throws {
        let app = try withASum()
        for message in try app.send(.blur(sid: 1)) {
            if case let .result(_, _, outputs) = message { app.apply(outputs) }
        }
        #expect(app.ghost == nil && app.panels == [true, false])
    }

    @Test func aFieldThatTurnsSecureLosesIt() throws {
        let app = try withASum()
        try app.focus(WireField(app: "win:notepad.exe", process: "notepad.exe", secure: true, scopes: [31], layout: "00000409"))
        #expect(app.ghost == nil && app.panels == [true, false], "\(app.pushes)")
        let reads = app.reads.count
        try app.type("3+5=")
        app.pass(1)
        #expect(app.ghost == nil && app.reads.count == reads && app.commits.isEmpty)
    }

    enum Nowhere: CaseIterable {
        case password, passwordScope, privateWindow, readOnly, lowIntegrity, appContainer, terminal
        case passwordManager, packagedPasswordManager, passwordManagerWithoutApp

        var peer: WirePeer {
            switch self {
            case .lowIntegrity: WirePeer(integrity: .low)
            case .appContainer: WirePeer(integrity: .medium, appContainer: true)
            default: .trustedClient
            }
        }

        var field: WireField {
            let (app, process) = program
            let scopes = self == .passwordScope ? [31] : self == .privateWindow ? [61] : [0]
            return WireField(app: app, process: process, secure: self == .password, readOnly: self == .readOnly, scopes: scopes,
                             layout: "00000409")
        }

        private var program: (app: String, process: String) {
            switch self {
            case .terminal: ("win:windowsterminal.exe", "WindowsTerminal.exe")
            case .passwordManager: ("win:keepassxc.exe", "KeePassXC.exe")
            case .packagedPasswordManager: ("win:8bitSolutionsLLC.bitwardendesktop_h4e712dmw3xyy!bitwardendesktop", "Bitwarden.exe")
            case .passwordManagerWithoutApp: ("", "KeePassXC.exe")
            default: ("win:notepad.exe", "notepad.exe")
            }
        }
    }

    @Test(arguments: Nowhere.allCases)
    func nothingIsOfferedAndTheFieldIsNotRead(place: Nowhere) throws {
        let app = try App(peer: place.peer, field: place.field)
        try app.type("3+5=")
        app.pass(5)
        #expect(app.reads.isEmpty && app.pushes.isEmpty && app.panels.isEmpty && app.ghost == nil, "\(place): \(app.pushes)")
        #expect(try !app.pressTab() && app.commits.isEmpty, "\(place)")
    }

    @Test func anEngineWithoutAutocompleteAsksForNoRead() throws {
        let app = try App(offers: false, limits: WireLimits())
        try app.type("3+5=")
        app.pass(5)
        try app.reportCaret()
        #expect(app.pushes.isEmpty && app.panels.isEmpty && app.ghost == nil)
        #expect(try !app.pressTab() && app.commits.isEmpty)
    }

    @Test(arguments: [("", " kg"), ("100+", nil)] as [(String, String?)])
    func textThatFollowsOrMayFollowMeansNoAnswer(before: String, after: String?) throws {
        let app = try App()
        (app.before, app.after) = (before, after)
        try app.type("3+5=".replacingOccurrences(of: "+", with: before.isEmpty ? "+" : "-"))
        app.pass(1)
        #expect(app.ghost == nil && app.panels.isEmpty && app.commits.isEmpty, "\(app.pushes)")
    }

    @Test func escapeBeforeItIsShownIsTheApps() throws {
        let app = try App()
        try app.type("3+5=")
        #expect(app.ghost == nil && app.panels.isEmpty)
        #expect(try !app.press(App.escape), "nobody has seen a suggestion")
        app.pass(1)
        #expect(app.ghost == nil && app.panels.isEmpty)
    }

    @Test func tabBeforeItIsShownIsTheApps() throws {
        let app = try App()
        app.answersReads = false
        try app.type("3+5=")
        app.pass(0.3)
        #expect(app.reads.count == 1 && app.ghost == nil && app.panels.isEmpty)
        #expect(try !app.press(App.tab) && app.commits.isEmpty, "nobody has seen a suggestion: \(app.commits)")
    }

    @Test func aReadTheAppRefusesShowsNothingAndTheNextSumIsAnswered() throws {
        let app = try App()
        app.answersReads = false
        try app.type("3+5=")
        app.pass(0.1)
        let read = try #require(app.reads.last)
        try app.send(.applied(re: read, ok: false, reason: "readOnly", ctx: nil))
        app.pass(1)
        #expect(app.ghost == nil && app.panels.isEmpty)
        app.answersReads = true
        try app.type(" ")
        app.pass(0.1)
        #expect(app.ghost == "8" && app.panels == [true], "one space keeps the sum's answer")
        try app.type("and 2+2=")
        app.pass(0.1)
        #expect(app.ghost == "4" && app.panels == [true, false, true])
    }

    @Test func aCommandOpenedWhileItIsShownKeepsThePanel() throws {
        let app = try withASum()
        app.before += "\n"
        try app.type("@")
        app.pass(1)
        #expect(app.ghost == nil && app.panelShown, "\(app.panels)")
        #expect(app.host.session?.composer.draft == "@" && app.before == "3+5=\n")
    }

    @Test func theNextSumIsAnsweredToo() throws {
        let app = try withASum()
        #expect(try app.pressTab())
        try app.type(" and 2+2=")
        app.pass(0.1)
        #expect(app.ghost == "4" && app.panels == [true, false, true] && app.before == "3+5=8 and 2+2=")
    }
}

struct WireAutocompleteCloudAcceptanceTests {
    static let start = "The first sentence of a long letter. "

    func whileOnThisPC<T>(_ body: () async throws -> T) async rethrows -> T {
        var platform = Platform.current
        platform.machineID = ScriptedCloud.pc
        return try await Platform.$override.withValue(platform, operation: body)
    }

    @Test func theRestOfTheSentenceComesAfterAPauseFromTheTextTheReadGave() async throws {
        try await whileOnThisPC {
            let cloud = ScriptedCloud(), app = try WireAutocompleteApp(cloud: cloud)
            app.before = Self.start + String(repeating: "More of the same goes here. ", count: 30)
            let lookedUp = try await app.settle { cloud.signInLookups > 0 }
            #expect(lookedUp)
            _ = try await app.settle(0.2) { false }
            try app.type("Sounds good, see you")
            #expect(app.reads.isEmpty && app.ghost == nil && cloud.asked.isEmpty)
            app.pass(2)
            #expect(app.reads.count == 1)
            #expect(try await app.settle { app.ghost != nil }, "\(cloud.asked.count) asked")
            #expect(app.ghost == " tomorrow at noon." && app.panels == [true] && cloud.asked.count == 1)
            #expect(cloud.asked.first?.contains(Self.start.dropLast()) == true, "the read tells more than a key does")
            #expect(try app.pressTab() && app.commits == [" tomorrow at noon."] && app.panels == [true, false])
        }
    }

    @Test func signedInWordsTypedInAPackagedPasswordManagerAreNotSent() async throws {
        try await whileOnThisPC {
            let cloud = ScriptedCloud()
            let field = WireAutocompleteAcceptanceTests.Nowhere.packagedPasswordManager.field
            let app = try WireAutocompleteApp(cloud: cloud, field: field)
            _ = try await app.settle(1) { cloud.signInLookups > 0 }
            _ = try await app.settle(0.2) { false }
            try app.type("Sounds good, see you")
            app.pass(5)
            _ = try await app.settle(0.5) { !cloud.asked.isEmpty }
            #expect(cloud.asked.isEmpty && app.reads.isEmpty && app.ghost == nil && app.panels.isEmpty, "\(app.reads.count) reads")
            #expect(try !app.pressTab() && app.commits.isEmpty)
        }
    }

    @Test func signedOutPlainWordsOfferNothingAndNothingIsSent() async throws {
        try await whileOnThisPC {
            let cloud = ScriptedCloud(signedIn: false), app = try WireAutocompleteApp(cloud: cloud)
            let lookedUp = try await app.settle { cloud.signInLookups > 0 }
            #expect(lookedUp)
            try app.type("Sounds good, see you")
            app.pass(5)
            _ = try await app.settle(0.3) { !cloud.asked.isEmpty }
            #expect(cloud.asked.isEmpty && app.ghost == nil && app.panels.isEmpty)
            #expect(try !app.pressTab() && app.commits.isEmpty)
        }
    }
}
