import Foundation
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension HostRun {
    func checkStrictInvariants() {
        let wrong = ledger.mismatches(in: host.document)
        if !wrong.isEmpty {
            let listed = wrong.map { "\"\($0.character)\" \($0.has) times, put in \($0.should)" }.joined(separator: "; ")
            fail("characters lost or doubled: \(listed)\(state)")
        }
        if !host.marked.isEmpty { fail("marked text \(Self.quote(host.marked)) in the field after a step\(state)") }
        let input = host.panel?.input.map { $0.prompt + $0.text } ?? ""
        let typing = !(host.panel?.input?.text.isEmpty ?? true)
        if focused, !inABC, host.composer.isComposing, host.panel == nil {
            fail("composing \(Self.quote(host.composer.markedText)) with no panel\(state)")
        }
        if typing, !host.composer.isComposing {
            fail("the panel's input line \(Self.quote(input)) with nothing composed\(state)")
        }
        if started, !focused || inABC, host.panel != nil {
            fail("the panel shown in a field that lost the focus\(state)")
        }
    }

    static func firstStrictFailure(_ header: [String], _ steps: [String], on profile: HostProfile) -> HostFailure? {
        guard let scenario = try? HostCaseParser.parse(HostStress.text(header, steps), fallbackName: "stress") else {
            return HostFailure(line: 0, message: "the scenario can't be read")
        }
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            let run = HostRun(scenario, profile: profile)
            run.strict = true
            return run.run().first
        }
    }

    static func kind(of message: String) -> String {
        String(message.prefix { !"\"[(0123456789".contains($0) }).trimmingCharacters(in: .whitespaces)
    }
}
