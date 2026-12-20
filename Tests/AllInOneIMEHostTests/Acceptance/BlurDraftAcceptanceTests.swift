import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct BlurDraftAcceptanceTests {
    private static func run(_ source: String, on profile: HostProfile) throws -> (run: HostRun, failures: [HostFailure]) {
        let scenario = try HostCaseParser.parse(source, fallbackName: "blur-draft")
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            let run = HostRun(scenario, profile: profile)
            return (run, run.run())
        }
    }

    @Test(arguments: HostProfile.allCases)
    func atListKeptOnBlurAndRestoredOnReturn(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG english
            TEXT "你好\\n|"
            TYPE "@q"
            EXPECT doc "你好\\n|"
            EXPECT marked none
            EXPECT preedit "q"
            EXPECT panel shown
            FOCUS away
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS back
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel shown
            EXPECT preedit "q"
            KEY enter
            TYPE "hi"
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel shown
            EXPECT preedit "question › hi"
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "你好\n", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func atListKeptAcrossOtherAppAndTypingContinues(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG english
            TEXT "你好\\n|"
            TYPE "@q"
            EXPECT preedit "q"
            EXPECT panel shown
            FOCUS otherapp
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS back
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel shown
            EXPECT preedit "q"
            TYPE "u"
            EXPECT preedit "qu"
            EXPECT panel shown
            KEY tab
            TYPE "ok"
            EXPECT preedit "question › ok"
            EXPECT panel shown
            EXPECT doc "你好\\n"
            KEY escape
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "你好\n", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func pinyinKeptOnBlurAndRestoredOnReturn(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE nihao
            EXPECT doc "Hi |"
            EXPECT marked none
            EXPECT preedit "ni hao"
            EXPECT panel shown
            FOCUS away
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS back
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel shown
            EXPECT preedit "ni hao"
            KEY space
            EXPECT doc "Hi 你好"
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "Hi 你好", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func pinyinKeptAcrossOtherAppAndTypingContinues(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE ni
            EXPECT doc "Hi |"
            EXPECT marked none
            EXPECT preedit "ni"
            EXPECT panel shown
            FOCUS otherapp
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS back
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel shown
            EXPECT preedit "ni"
            TYPE hao
            EXPECT preedit "ni hao"
            EXPECT panel shown
            KEY space
            EXPECT doc "Hi 你好"
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "Hi 你好", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func pinyinRestoredOnReturnStillRespondsToReturn(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE nihao
            EXPECT preedit "ni hao"
            EXPECT panel shown
            FOCUS away
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS back
            EXPECT panel shown
            EXPECT preedit "ni hao"
            KEY enter
            EXPECT doc "Hi nihao"
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "Hi nihao", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func atListDroppedWhenFocusMovesToOtherField(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG english
            TEXT "你好\\n|"
            TYPE "@q"
            EXPECT preedit "q"
            EXPECT panel shown
            FOCUS away
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS other
            EXPECT doc ""
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            TYPE "abc"
            EXPECT doc "abc"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS away
            FOCUS back
            EXPECT doc "你好\\n"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "你好\n", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func pinyinDroppedWhenFocusMovesToOtherField(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE nihao
            EXPECT preedit "ni hao"
            EXPECT panel shown
            FOCUS away
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS other
            EXPECT doc ""
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            TYPE wo
            EXPECT preedit "wo"
            EXPECT panel shown
            KEY space
            EXPECT doc "我"
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            FOCUS away
            FOCUS back
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "Hi ", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func clickInsideFieldDropsPinyin(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE nihao
            EXPECT marked none
            EXPECT preedit "ni hao"
            EXPECT panel shown
            CLICK inside 0
            EXPECT doc "|Hi "
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            TYPE wo
            KEY space
            EXPECT doc "我|Hi "
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "我Hi ", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func clickOutsideFieldDropsPinyinAndReturnStaysClean(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE nihao
            EXPECT marked none
            EXPECT preedit "ni hao"
            EXPECT panel shown
            CLICK outside
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            FOCUS away
            FOCUS back
            EXPECT doc "Hi "
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "Hi ", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func clickInsideFieldWithAtListUnchanged(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG english
            TEXT "你好\\n|"
            TYPE "@q"
            EXPECT marked none
            EXPECT preedit "q"
            EXPECT panel shown
            CLICK inside 0
            EXPECT doc "|你好\\n@q"
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "你好\n@q", "[\(profile.rawValue)] field text: \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func clickOutsideFieldWithAtListUnchanged(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG english
            TEXT "你好\\n|"
            TYPE "@q"
            EXPECT marked none
            EXPECT preedit "q"
            EXPECT panel shown
            CLICK outside
            EXPECT doc "你好\\n@q"
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            FOCUS away
            FOCUS back
            EXPECT doc "你好\\n@q"
            EXPECT marked none
            EXPECT preedit none
            EXPECT panel hidden
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "你好\n@q", "[\(profile.rawValue)] field text: \(run.host.document)")
    }
}
