import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct HostDraftTests {
    static func run(_ source: String, on profile: HostProfile, before: (HostRun) -> Void = { _ in }) throws
        -> (run: HostRun, failures: [HostFailure], insertions: [FakeHost.Insertion]) {
        let scenario = try HostCaseParser.parse(source, fallbackName: "draft")
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            let run = HostRun(scenario, profile: profile)
            let insertions = Locked<[FakeHost.Insertion]>(initialState: [])
            let watched = run.host.inserted
            run.host.inserted = { change in
                insertions.withLock { $0.append(change) }
                watched?(change)
            }
            run.strict = true
            before(run)
            let failures = run.run()
            return (run, failures, insertions.withLock { $0 })
        }
    }

    static func typedAndChecked(_ text: String, field: String) -> String {
        text.map { character -> String in
            let key = character == "\"" ? "\\\"" : String(character)
            return "TYPE \"\(key)\"\nEXPECT doc \"\(field)\"\nEXPECT marked none"
        }.joined(separator: "\n")
    }

    @Test(arguments: HostProfile.allCases)
    func aCommandDraftIsNeverInTheField(_ profile: HostProfile) throws {
        for language in ["english", "chinese"] {
            let (run, failures, insertions) = try Self.run("""
                LANG \(language)
                TEXT "Hi\\n|"
                \(Self.typedAndChecked("@question what is the plan for today", field: "Hi\\n|"))
                EXPECT preedit "question › what is the plan for today"
                EXPECT panel shown
                KEY escape
                EXPECT doc "Hi\\n|"
                EXPECT marked none
                """, on: profile)
            #expect(failures.isEmpty, "\(language): \(failures)")
            #expect(insertions.isEmpty, "\(language): \(insertions)")
            #expect(run.host.document == "Hi\n")
        }
    }

    @Test(arguments: HostProfile.allCases)
    func aLongPasteIntoADraftIsNeverInTheField(_ profile: HostProfile) throws {
        let line = "第一行 the first line of a long note, 0123456789.\n"
        let pasted = String(String(repeating: line, count: 60).prefix(2000))
        #expect(pasted.count == 2000)
        let (run, failures, insertions) = try Self.run("""
            LANG english
            TEXT "Hi\\n|"
            TYPE "@improve "
            KEY cmd+v
            EXPECT doc "Hi\\n|"
            EXPECT marked none
            EXPECT panel shown
            """, on: profile) { $0.host.clipboard = .text(pasted) }
        #expect(failures.isEmpty, "\(failures)")
        #expect(insertions.isEmpty, "\(insertions.map { $0.text.prefix(40) })")
        let input = run.host.panel?.input.map { $0.prompt + $0.text } ?? ""
        #expect(input.hasPrefix("improve › 第一行 the first line") && input.count > 1000, "the paste is the draft's: \(input.prefix(60))…")
        run.press(.key(.escape, modifiers: []))
        #expect(run.host.document == "Hi\n" && run.host.marked.isEmpty)
    }

    @Test(arguments: HostProfile.allCases)
    func dictationInProgressIsNeverInTheField(_ profile: HostProfile) async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            let (run, _, _) = try Self.run("LANG chinese\nTEXT \"Hi |\"\nWAIT 10ms", on: profile)
            let host = run.host
            var insertions: [FakeHost.Insertion] = []
            let watched = host.inserted
            host.inserted = { change in
                insertions.append(change)
                watched?(change)
            }
            host.session.services.voiceSupported = { true }
            host.session.services.isVoiceKeyHeld = { true }
            let settings = host.session.services.loadSettings
            host.session.services.loadSettings = {
                var config = settings()
                config.voiceInput = true
                return config
            }
            host.focus()
            host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: run.now))
            host.fireTimers()
            guard case let .startVoice(id, _)? = host.platformActions.last else {
                Issue.record("[\(profile.rawValue)] no dictation: \(host.platformActions)")
                return
            }
            for heard in ["今天", "今天下午", "今天下午三点开会"] {
                host.send(.voice(.text(heard, id: id)))
                #expect(host.document == "Hi " && host.marked.isEmpty && insertions.isEmpty, "[\(profile.rawValue)] \(heard): \(host.document)")
                let shown = (host.panel?.input.map { $0.prompt + $0.text } ?? "") + (host.panel.map { "\($0)" } ?? "")
                #expect(shown.contains(heard), "[\(profile.rawValue)] what is heard shows in the panel: \(shown.prefix(200))")
            }
            host.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: run.now + 1))
            host.send(.voice(.finished("今天下午三点开会。", id: id)))
            #expect(host.document == "Hi 今天下午三点开会。" && host.marked.isEmpty, "[\(profile.rawValue)] \(host.document)")
            #expect(insertions.map(\.text) == ["今天下午三点开会。"], "the transcript once, when it is done: \(insertions)")
        }
    }
}
