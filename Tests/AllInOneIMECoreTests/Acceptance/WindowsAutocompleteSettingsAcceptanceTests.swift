import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct WindowsAutocompleteSettingsAcceptanceTests {
    static let signIn = "Sign in to AllInOneIME to use it"
    static let turnOnAgain = "Autocomplete now uses AllInOneIME Cloud; turn it on again"
    static let usedUp = "Today's suggestions are used up"
    static let agreed = #""autocomplete": true, "cloudAutocompleteMac": "\#(WindowsPC.id)""#

    struct Rig {
        let hosted: HostedRig
        let store = AutocompleteStore()
        let told = Locked(initialState: 0)
        var settings: SettingsRig { hosted.settings }
        var changes: Int { told.withLock { $0 } }

        init(_ members: String = HostedRig.config, code: String? = "c0de") throws {
            hosted = try HostedRig(members, code: code)
            var autocomplete = AutocompleteSettings(store: store)
            let (told, reset) = (told, autocomplete.accountChanged)
            autocomplete.accountChanged = {
                told.withLock { $0 += 1 }
                reset()
            }
            settings.service.autocomplete = autocomplete
        }

        func shown() throws -> SettingsDocument.Field { try #require(settings.field("autocomplete")) }

        func isOn() throws -> Bool {
            let config = try settings.config()
            return try shown().value == .bool(true) && config.autocomplete && config.cloudAutocompleteMac == WindowsPC.id
        }

        func saved() throws -> Data { try Data(contentsOf: settings.url) }

        private static let browser: HostedSettings.Browser = { page, accept in
            let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
            let back = try #require(URL(string: "\(HostedService.redirectURI)?code=c0de&state=\(state)"))
            #expect(accept(back))
        }

        func signInLeavesTheConfig(as text: String, noticed: Bool) {
            let (url, browse) = (settings.url, Self.browser)
            settings.service.hosted = HostedSettings(browser: { [weak service = settings.service] page, accept in
                try Data(text.utf8).write(to: url)
                if noticed { _ = service?.document() }
                try await browse(page, accept)
            }, open: { _ in }, session: hosted.http.session())
        }
    }

    static let broken = #"{"uiLanguage": "en", "provider": "#

    static func whileUnwritable(_ folder: URL, _ body: () async throws -> Void) async throws {
        #if os(Windows)
        let restore = try #require(denyWrites(in: folder))
        defer { restore() }
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        guard !FileManager.default.isWritableFile(atPath: folder.path) else { return }
        #endif
        #expect(throws: (any Error).self) { try Data().write(to: folder.appendingPathComponent("probe.txt")) }
        try await body()
    }

    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func theToggleIsThereOnlyWithAutocompleteAndAnAccountService(given: (autocomplete: Bool, hosted: Bool)) throws {
        let rig = try Rig()
        if !given.autocomplete { rig.settings.service.autocomplete = nil }
        if !given.hosted { rig.settings.service.hosted = nil }
        let sections = rig.settings.service.document().sections.filter { $0.fields.contains { $0.id == "autocomplete" } }
        #expect(sections.map(\.id) == (given.autocomplete && given.hosted ? ["general"] : []))
        #expect(sections.first?.fields.first { $0.id == "autocomplete" }?.kind ?? .toggle == .toggle)
        if sections.isEmpty { #expect(rig.settings.set("autocomplete", .bool(true))?.code == .unknownField) }
    }

    @Test(arguments: [HostedRig.config, HostedRig.config + ", " + agreed, #""provider": "anthropic""#])
    func signedOutItIsOffAndOffersTheSignIn(members: String) async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig(members)
            let field = try rig.shown()
            #expect(field.value == .bool(false) && field.status == Self.signIn && field.actions == ["signIn"], "\(field)")
            let before = try rig.saved()
            let problem = rig.settings.set("autocomplete", .bool(true))
            #expect(problem?.code == .failed && problem?.field == "autocomplete" && problem?.message == Self.signIn)
            #expect(try rig.saved() == before && rig.shown().value == .bool(false))
            #expect(rig.settings.set("autocomplete", .bool(false)) == nil)
            #expect(try !rig.settings.config().autocomplete && rig.settings.config().cloudAutocompleteMac == nil)
            #expect(rig.hosted.http.allRequests.isEmpty && rig.changes == 0)
        }
    }

    @Test(arguments: [HostedRig.config, #""provider": "anthropic""#])
    func theSignInOnTheToggleSignsInAndTurnsItOn(members: String) async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig(members)
            let provider = try rig.settings.config().ai
            #expect(await rig.settings.perform("autocomplete", "signIn") == nil)
            let field = try rig.shown()
            #expect(try rig.isOn() && field.status == nil && field.actions?.contains("signIn") != true, "\(field)")
            #expect(try rig.settings.config().ai == provider, "the AI is still the one chosen")
            #expect(rig.changes == 1)
            #expect(await rig.settings.perform("autocomplete", "signIn")?.code == .notChangeable, "already signed in")
        }
    }

    @Test func aFailedSignInChangesNothing() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig(code: nil)
            let before = try rig.saved()
            let problem = try #require(await rig.settings.perform("autocomplete", "signIn"))
            #expect(problem.code == .failed && problem.field == "autocomplete" && !problem.message.isEmpty)
            let field = try rig.shown()
            #expect(field.value == .bool(false) && field.actions == ["signIn"] && field.status == Self.signIn)
            #expect(try rig.saved() == before)
        }
    }

    @Test func aCancelledSignInChangesNothing() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            let opened = Locked(initialState: false)
            rig.settings.service.hosted = HostedSettings(browser: { _, _ in
                opened.withLock { $0 = true }
                try await Task.sleep(for: .seconds(600))
            }, open: { _ in }, session: rig.hosted.http.session())
            let before = try rig.saved()
            let settings = rig.settings
            let run = Task { await settings.perform("autocomplete", "signIn") }
            let deadline = Date().addingTimeInterval(20)
            while !opened.withLock({ $0 }), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
            try #require(opened.withLock { $0 })
            #expect(SettingsRig.problem(settings.service.performNow(SettingsAction(field: "autocomplete", name: "cancel"))) == nil)
            #expect(await run.value?.code == .cancelled)
            let field = try rig.shown()
            #expect(field.value == .bool(false) && field.actions == ["signIn"])
            #expect(try rig.saved() == before && rig.hosted.http.allRequests.isEmpty)
        }
    }

    @Test func anOrdinarySignInAsksToTurnItOnAgain() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig(HostedRig.config + ", " + Self.agreed)
            #expect(await rig.settings.perform("hosted.account", "signIn") == nil)
            #expect(try rig.settings.config().cloudAutocompleteMac == nil && rig.settings.config().autocomplete)
            let field = try rig.shown()
            #expect(field.value == .bool(false) && field.status == Self.turnOnAgain && field.actions?.contains("signIn") != true)
            #expect(rig.changes == 1)
            #expect(rig.settings.set("autocomplete", .bool(true)) == nil)
            #expect(try rig.isOn() && rig.shown().status == nil)
        }
    }

    @Test func anOrdinarySignInDoesNotTurnItOn() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            #expect(await rig.settings.perform("hosted.account", "signIn") == nil)
            let field = try rig.shown()
            #expect(try field.value == .bool(false) && field.status == nil && !rig.settings.config().autocomplete)
        }
    }

    @Test func signedInItGoesOnAndOff() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            #expect(await rig.settings.perform("hosted.account", "signIn") == nil)
            #expect(rig.settings.set("autocomplete", .bool(true)) == nil)
            #expect(try rig.isOn())
            #expect(rig.settings.set("autocomplete", .bool(false)) == nil)
            #expect(try rig.shown().value == .bool(false) && rig.settings.config().cloudAutocompleteMac == nil)
        }
    }

    @Test func signingOutTellsAutocompleteAndTurnsTheToggleOff() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            #expect(await rig.settings.perform("autocomplete", "signIn") == nil)
            #expect(await rig.settings.perform("hosted.account", "signOut") == nil)
            #expect(rig.changes == 2)
            let field = try rig.shown()
            #expect(field.value == .bool(false) && field.status == Self.signIn && field.actions == ["signIn"])
        }
    }

    @Test func todaysSuggestionsUsedUpIsSaidAndItStaysOn() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            #expect(await rig.settings.perform("autocomplete", "signIn") == nil)
            rig.store.cloudFailed(ProviderError.quotaExhausted, uptime: 0)
            #expect(try rig.isOn() && rig.shown().status == Self.usedUp)
        }
    }

    @Test func aSignInTheCloudNoLongerTakesIsAskedForAgainAndThenWorks() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            #expect(await rig.settings.perform("autocomplete", "signIn") == nil)
            rig.store.cloudFailed(ProviderError.signedOut, uptime: 0)
            let field = try rig.shown()
            #expect(field.value == .bool(false) && field.status == Self.signIn && field.actions == ["signIn"])
            #expect(rig.settings.set("autocomplete", .bool(true))?.message == Self.signIn)
            #expect(await rig.settings.perform("autocomplete", "signIn") == nil)
            #expect(try rig.isOn() && rig.shown().status == nil)
        }
    }

    @Test func aSignInWhoseSwitchCannotBeSavedFailsWithTheReasonAndStaysOff() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            let before = try rig.saved()
            try await Self.whileUnwritable(rig.settings.url.deletingLastPathComponent()) {
                let problem = try #require(await rig.settings.perform("autocomplete", "signIn"))
                #expect(problem.code == .failed && problem.field == "autocomplete", "\(problem)")
                #expect(problem.message.contains("Couldn't save"), "\(problem.message)")
                #expect(try rig.shown().value == .bool(false) && rig.saved() == before)
            }
            #expect(try rig.shown().value == .bool(false) && !rig.settings.config().autocomplete)
            #expect(rig.settings.set("autocomplete", .bool(true)) == nil)
            #expect(try rig.isOn(), "signed in, it can be turned on once the file can be written")
        }
    }

    @Test(arguments: [false, true])
    func aSignInThatFindsTheConfigUnreadableFailsAndLeavesTheFile(noticed: Bool) async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            let before = try rig.saved()
            rig.signInLeavesTheConfig(as: Self.broken, noticed: noticed)
            let problem = try #require(await rig.settings.perform("autocomplete", "signIn"))
            #expect(problem.field == "autocomplete" && !problem.message.isEmpty, "\(problem)")
            #expect(try rig.saved() == Data(Self.broken.utf8))
            #expect(rig.settings.field("autocomplete")?.value != .bool(true))
            #expect(try rig.saved() == Data(Self.broken.utf8), "looking changes nothing either")
            try before.write(to: rig.settings.url)
            #expect(try rig.shown().value == .bool(false) && rig.saved() == before)
        }
    }

    @Test func anOrdinarySignInWithNothingToChangeNeedsNoSave() async throws {
        try await WindowsPC.whileOnIt {
            let rig = try Rig()
            try await Self.whileUnwritable(rig.settings.url.deletingLastPathComponent()) {
                #expect(await rig.settings.perform("hosted.account", "signIn") == nil)
                #expect(rig.settings.field("hosted.account")?.actions == ["signOut"])
            }
            let other = try Rig()
            other.signInLeavesTheConfig(as: Self.broken, noticed: true)
            #expect(await other.settings.perform("hosted.account", "signIn") == nil)
            #expect(try other.saved() == Data(Self.broken.utf8))
        }
    }
}
