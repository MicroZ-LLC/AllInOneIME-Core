import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct HostFieldSwitchTests {
    private static func run(_ source: String, on profile: HostProfile) throws -> (run: HostRun, failures: [HostFailure]) {
        let scenario = try HostCaseParser.parse(source, fallbackName: "field-switch")
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            let run = HostRun(scenario, profile: profile)
            return (run, run.run())
        }
    }

    @Test(arguments: HostProfile.allCases)
    func atListDroppedWhenAnotherFieldOfTheSameAppTakesTheFocus(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG english
            TEXT "你好\\n|"
            TYPE "@q"
            EXPECT preedit "q"
            EXPECT panel shown
            FOCUS away
            EXPECT doc "你好\\n"
            EXPECT panel hidden
            EXPECT nolost
            FOCUS otherfield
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
        #expect(run.host.document == "你好\n" && !run.host.session.keepsDraft, "[\(profile.rawValue)] \(run.host.document)")
    }

    @Test(arguments: HostProfile.allCases)
    func pinyinDroppedWhenAnotherFieldOfTheSameAppTakesTheFocus(_ profile: HostProfile) throws {
        let (run, failures) = try Self.run("""
            LANG chinese
            TEXT "Hi |"
            TYPE nihao
            EXPECT preedit "ni hao"
            FOCUS otherfield
            EXPECT doc ""
            EXPECT marked none
            EXPECT panel hidden
            EXPECT preedit none
            TYPE wo
            EXPECT preedit "wo"
            KEY space
            EXPECT doc "我"
            EXPECT panel hidden
            EXPECT nolost
            FOCUS away
            FOCUS back
            EXPECT doc "Hi "
            EXPECT panel hidden
            EXPECT preedit none
            EXPECT nolost
            """, on: profile)
        #expect(failures.isEmpty, "[\(profile.rawValue)] \(failures)")
        #expect(run.host.document == "Hi " && !run.host.session.keepsDraft, "[\(profile.rawValue)] \(run.host.document)")
    }

    @Test func aDraftKeptOnceTheInputSourceIsABCIsCaught() throws {
        let (run, failures) = try Self.run("LANG chinese\nTEXT \"Hi |\"\nTYPE nihao\nFOCUS away", on: .nstextview)
        #expect(failures.isEmpty && run.host.session.keepsDraft && run.host.panel == nil, "\(failures)")
        run.checkInvariants()
        #expect(run.failures.isEmpty, "kept for the field, nothing showing: allowed. \(run.failures)")
        run.inABC = true
        run.checkInvariants()
        #expect(run.failures.count == 1 && run.failures.first?.message.contains("ABC") == true, "\(run.failures)")
        let (switched, none) = try Self.run("LANG chinese\nTEXT \"Hi |\"\nTYPE nihao\nSWITCH abc\nEXPECT doc \"Hi \"", on: .nstextview)
        #expect(none.isEmpty && !switched.host.session.keepsDraft && !switched.host.composer.isComposing, "\(none)")
    }
}
