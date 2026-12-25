import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct PresetVersionsAskedAgainTests {
    private func block(_ versions: [String]) -> String { "```drafts\n" + versions.joined(separator: "\n---\n") + "\n```" }

    private func improve(_ rig: QCRig, command: String = "improve") async {
        await rig.pick(command)
        await rig.type("helo wrld")
        await rig.key(enterKey)
    }

    private func labels(_ rig: QCRig) -> [String] { rig.panel.rows.filter { !$0.label.isEmpty }.map(\.label) }

    @Test func twoVersionsWhereThreeWereAskedForAreAskedForOnceMore() async {
        let rig = QCRig()
        QCStubProtocol.enqueue(rig.host, .answer(block(["Hello, world.", "Hi, world."])),
                               .answer(block(["One.", "Two.", "Three."])))
        await improve(rig)
        #expect(rig.requests.count == 2 && labels(rig) == ["1", "2", "3", "0"], "\(rig.requests.count) \(labels(rig))")
    }

    @Test func threeVersionsAreNotAskedForAgain() async {
        let rig = QCRig()
        QCStubProtocol.enqueue(rig.host, .answer(block(["One.", "Two.", "Three."])))
        await improve(rig)
        #expect(rig.requests.count == 1 && labels(rig) == ["1", "2", "3", "0"])
    }

    @Test func theFullerAnswerStaysAndNoThirdIsAskedFor() async {
        let rig = QCRig()
        QCStubProtocol.enqueue(rig.host, .answer(block(["Hello, world.", "Hi, world."])), .answer(block(["Only one."])))
        await improve(rig)
        #expect(rig.requests.count == 2 && labels(rig) == ["1", "2", "0"])
        #expect(rig.panel.rows.first { $0.label == "1" }?.text == "Hello, world.")
    }

    @Test func aFailedSecondRequestKeepsTheFirstAnswer() async {
        let rig = QCRig()
        QCStubProtocol.enqueue(rig.host, .answer(block(["Hello, world.", "Hi, world."])), .status(400))
        await improve(rig)
        #expect(rig.requests.count == 2 && labels(rig) == ["1", "2", "0"], "\(labels(rig))")
    }

    @Test func oneVersionInItsBlockIsAskedForOnceMoreAndAPlainAnswerIsNot() async {
        let block = QCRig(), plain = QCRig()
        QCStubProtocol.enqueue(block.host, .answer(self.block(["Hello, world."])), .answer(self.block(["One.", "Two.", "Three."])))
        await improve(block)
        #expect(block.requests.count == 2 && labels(block) == ["1", "2", "3", "0"], "\(labels(block))")
        QCStubProtocol.enqueue(plain.host, .answer("Hello, world."))
        await improve(plain)
        #expect(plain.requests.count == 1 && labels(plain) == ["1", "0"], "\(labels(plain))")
    }

    @Test func aPromptThatSaysItsOwnNumberIsHeldToIt() async {
        let two = QCRig { $0.presetCommands = ["improve": PresetOverride(prompt: "Fix it. Give 2 versions.")] }
        QCStubProtocol.enqueue(two.host, .answer(block(["One.", "Two."])))
        await improve(two)
        #expect(two.requests.count == 1 && labels(two) == ["1", "2", "0"])
        let free = QCRig { $0.presetCommands = ["improve": PresetOverride(prompt: "Make it warmer.")] }
        QCStubProtocol.enqueue(free.host, .answer(block(["One."])))
        await improve(free)
        #expect(free.requests.count == 1 && labels(free) == ["1", "0"])
    }
}
