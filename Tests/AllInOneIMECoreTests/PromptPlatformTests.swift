import Foundation
import Testing
@testable import AllInOneIMECore

struct PromptPlatformTests {
    struct Sent: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let named: [String]
        let text: @Sendable () -> String

        init(_ name: String, names named: String..., text: @escaping @Sendable () -> String) {
            (testDescription, self.named, self.text) = (name, named, text)
        }
    }

    static let edit = "The user selected a text in a text field on a Mac and gave an instruction for it;"
    static let insert = "The user is typing in a text field on a Mac, and your reply is inserted at their cursor as is."
    static let guide = "The user is typing with AllInOneIME, a macOS input method. If the question is about AllInOneIME,"
    static let doctor = "You help the user of AllInOneIME, an input method on a Mac, find out why something doesn't work. "
        + "Checks of the setup ran on this Mac; answer from their results only."
    static let settings = "You change the settings of AllInOneIME, an input method on a Mac, as the user describes them."
    static let remembered = "rememberQuestions: true or false: @question keeps recent questions on this Mac — now true"
    static let magicKey = "it replaces a key combination (magicChord, such as ⌥Space), which is set in Settings only"

    static let prompts = [
        Sent("question", names: insert) { Prompt.commandSystem(.question) },
        Sent("custom command", names: insert) {
            Prompt.commandSystem(Command(name: "brief", kind: .generate, custom: CustomCommand(name: "brief", type: .prompt, prompt: "Be brief.")))
        },
        Sent("edit command", names: edit) { Prompt.commandSystem(.edit) },
        Sent("user guide", names: guide) { Prompt.userGuide("EXCERPTS") },
        Sent("question with the user guide", names: insert, guide) {
            Prompt.commandRequest(.question, input: "how do I add a language", config: .default, guide: "EXCERPTS").system.map(\.text).joined()
        },
        Sent("awsProfiles tool", names: "Lists the AWS profiles on this Mac and their regions (names only).") {
            tools.filter { $0.name == "awsProfiles" }.map(\.description).joined()
        },
        Sent("doctor with tools", names: doctor) { DoctorService.system(findings, tools: true) },
        Sent("doctor with results", names: doctor) { DoctorService.system(findings, tools: false) },
    ]

    static let scopes = [AIConfigPrompt.Scope.everything] + AIConfigPrompt.Part.allCases.map { AIConfigPrompt.Scope(parts: [$0]) }

    static var tools: [GuidedTool] {
        AIConfigService.Tools(findApps: { _ in "" }, awsProfiles: { "" }, languagePacks: { "" }).guided
    }

    static var findings: [Doctor.Finding] {
        var facts = Doctor.Facts()
        facts.config = .default
        facts.packs = [.chinese: .missing]
        return Doctor.findings(facts, language: "en")
    }

    static func on<T>(_ terms: PlatformTerms, _ body: () -> T) -> T {
        var platform = Platform.current
        platform.terms = terms
        return Platform.$override.withValue(platform, operation: body)
    }

    static func onWindows(_ text: String) -> String {
        text.replacingOccurrences(of: #"\bmacOS\b"#, with: "Windows", options: .regularExpression)
            .replacingOccurrences(of: #"\bMac\b"#, with: "Windows PC", options: .regularExpression)
            .replacingOccurrences(of: "⌥Space", with: "Alt+Space")
            .replacingOccurrences(of: #"(?<=\n)- iCloudSync\.enabled[^\n]*\n?"#, with: "", options: .regularExpression)
    }

    static func namesAMac(_ text: String) -> Bool {
        text.range(of: #"\b(macs?|macos|macbooks?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func expectEachSystemNamed(_ named: [String], in text: () -> String) {
        let mac = on(.mac, text), windows = on(.windows, text)
        for sentence in named {
            #expect(mac.contains(sentence))
            #expect(windows.contains(onWindows(sentence)))
        }
        #expect(!mac.contains("Windows"))
        #expect(!namesAMac(windows))
        #expect(windows == onWindows(mac))
    }

    @Test(arguments: prompts)
    func aPromptNamesThePlatformsComputerAndSystem(prompt: Sent) {
        Self.expectEachSystemNamed(prompt.named, in: prompt.text)
    }

    @Test(arguments: scopes, [true, false])
    func theSettingsPromptNamesThePlatformsComputerInEveryScope(scope: AIConfigPrompt.Scope, compact: Bool) {
        let named = [Self.settings] + (scope.parts.contains(.questions) ? [Self.remembered] : [])
            + (scope.parts.contains(.magicKey) ? [Self.magicKey] : [])
        for refining in [true, false] {
            Self.expectEachSystemNamed(named) {
                AIConfigPrompt.system(AIConfigPrompt.Context(config: .default), compact: compact, refining: refining, scope: scope)
            }
        }
    }

    @Test(arguments: [nil, MagicChord.recommended], [true, false])
    func theMagicKeyLineHasNoMacKeySymbolOnWindows(chord: KeyShortcut?, compact: Bool) {
        var config = Config.default
        config.magicChord = chord
        let line = Self.on(.windows) { [config] in AIConfigPrompt.magicKeyLine(config, compact: compact).text }
        #expect(line.contains("such as Alt+Space"))
        #expect(line.hasSuffix("now the key combination Alt+Space") == (chord != nil))
        #expect(!line.contains { "⌘⌥⌃⇧␣⏎⌤⌫⌦⇥⎋↖↘⇞⇟".contains($0) })
    }

    @Test func noToolOfTheSettingsAssistantNamesAMacOnWindows() {
        let descriptions = Self.on(.windows) { Self.tools.flatMap { [$0.description] + $0.arguments.map(\.description) } }
        #expect(descriptions.count > 1)
        #expect(!descriptions.contains(where: Self.namesAMac))
    }

    @Test(arguments: [PlatformTerms.mac, .windows])
    func theBugReportsPromptNamesNoSystem(terms: PlatformTerms) {
        for system in Self.on(terms, { [IssueDraft.system, Prompt.commandSystem(.reportIssue)] }) {
            #expect(system.hasPrefix("You write a bug report for AllInOneIME, an input method, from what its user wrote"))
            #expect(!Self.namesAMac(system) && !system.contains("Windows"))
        }
    }
}
