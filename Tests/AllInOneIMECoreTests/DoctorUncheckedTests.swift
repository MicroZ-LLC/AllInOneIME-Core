import Foundation
import Testing
@testable import AllInOneIMECore

struct DoctorUncheckedTests {
    @Test func whatIsNotCheckedYetIsLeftOut() {
        var facts = Doctor.Facts()
        facts.config = .default
        facts.unchecked = Set(Doctor.Area.allCases).subtracting([.connection, .inputMethod, .secureInput])
        let first = Doctor.findings(facts, language: "en")
        #expect(Set(first.map(\.area)) == [.inputMethod, .secureInput], "\(first.map(\.area))")
        #expect(!first.contains { $0.area == .recentErrors })
        facts.unchecked.remove(.recentErrors)
        #expect(Doctor.findings(facts, language: "en").contains { $0.area == .recentErrors && $0.status == .ok })
        facts.unchecked = []
        var whole = facts
        whole.unchecked = []
        #expect(Doctor.findings(facts, language: "en") == Doctor.findings(whole, language: "en"))
        #expect(Doctor.findings(facts, language: "en").count > first.count)
    }

    @Test func checksRunAgainKeepWhatTheLastFoundMeanwhile() {
        var before = Doctor.Facts()
        before.config = .default
        before.accessibility = .denied
        let last = Doctor.findings(before, language: "en")
        #expect(last.contains { $0.area == .permissions && $0.status != .ok })
        var partial = Doctor.Facts()
        partial.unchecked = Set(Doctor.Area.allCases).subtracting([.connection, .inputMethod, .secureInput, .iCloudSync])
        let shown = Doctor.findings(partial, language: "en", keeping: last)
        #expect(shown.contains { $0.area == .permissions && $0.status != .ok }, "the problem stays while it's checked again")
        #expect(shown.first?.status != .ok && Set(shown.map(\.area)) == Set(last.map(\.area)))
        #expect(shown == Doctor.ordered(shown))
        partial.unchecked = []
        partial.config = .default
        partial.accessibility = .granted
        #expect(Doctor.findings(partial, language: "en", keeping: last) == Doctor.findings(partial, language: "en"))
    }

    @Test func theConnectionTestShowsWhileItRuns() {
        var facts = Doctor.Facts()
        facts.config = .default
        facts.unchecked = [.permissions]
        facts.connection = .running
        #expect(Doctor.findings(facts, language: "en").contains { $0.area == .connection })
        #expect(!Doctor.findings(facts, language: "en").contains { $0.area == .permissions })
    }
}
