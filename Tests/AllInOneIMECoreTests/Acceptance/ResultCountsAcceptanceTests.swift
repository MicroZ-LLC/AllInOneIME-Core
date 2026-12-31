import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ResultCountsAcceptanceTests {
    enum Used: String, CaseIterable, Sendable {
        case improve, translate, reply, question, tidy, kindly, polish

        var name: String {
            switch self {
            case .improve, .polish: "improve"
            case .translate, .reply, .question: rawValue
            case .tidy: "own"
            case .kindly: "plugin"
            }
        }
    }

    func ask(_ used: Used, _ field: RCField) throws {
        switch used {
        case .improve, .tidy: try field.rig.ask("@\(used.rawValue) see you at 3")
        case .translate: try field.rig.ask("@translate 你好", versions: ["Hello there."])
        case .reply: try field.askReply()
        case .question: try field.rig.ask("@question hello", versions: ["Hi there."])
        case .kindly:
            let plugin = InstalledPlugin(manifest: PluginManifest(name: "kindly", version: "1.0.0", type: .prompt, prompt: "Be kind."),
                                         directory: URL(fileURLWithPath: "/nonexistent/kindly"), isLocal: true)
            field.rig.session.services.plugins = { _ in [plugin] }
            field.rig.leaveAndComeBack()
            try field.rig.ask("@kindly see you at 3")
        case .polish:
            field.world.config.presetCommands["improve"] = PresetOverride(name: "polish")
            field.rig.leaveAndComeBack()
            try field.rig.ask("@polish see you at 3")
        }
    }

    @Test(arguments: Used.allCases)
    func aPickedVersionAndItsCommandZCountUnderTheCommandsName(_ used: Used) async throws {
        try await RCField.inEnglish { field in
            try ask(used, field)
            #expect(field.nothingStored, "counted while on screen: \(field.store.counts)")
            field.host.press(used == .question ? RCField.shiftEnter : RCField.one)
            try #require(!field.host.document.isEmpty && !field.host.composer.isComposing, "the premise: it went in")
            #expect(field.tally(used.name) == RCTally(inserted: 1) && field.names == [used.name], "\(field.store.counts)")
            field.host.press(RCField.undo)
            #expect(field.tally(used.name) == RCTally(inserted: 1, takenBack: 1) && field.names == [used.name], "\(field.store.counts)")
        }
    }

    @Test(arguments: RCKind.allCases, RCPick.allCases)
    func aVersionPickedByKeyOrClickCounts(_ kind: RCKind, _ way: RCPick) async throws {
        try await RCField.inEnglish { field in
            try field.ask(kind)
            try field.pick(way, of: kind)
            #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "\(field.store.counts)")
            field.host.press(RCField.undo)
            #expect(field.tally(kind.rawValue) == RCTally(inserted: 1, takenBack: 1), "\(field.store.counts)")
        }
    }

    @Test(arguments: RCKind.allCases, RCPick.allCases)
    func aFinishedVersionPickedWhileAnotherIsWrittenCounts(_ kind: RCKind, _ way: RCPick) async throws {
        try await RCField.inEnglish { field in
            try field.start(kind, finished: 1)
            switch way {
            case .key: field.host.press(kind == .improve ? RCField.shiftEnter : RCField.one)
            case .click: try field.click { $0.text == kind.versions[0] }
            }
            try #require(field.host.document == kind.versions[0], "the premise: \(field.host.document)")
            #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "\(field.store.counts)")
            field.comeIn()
            field.host.press(RCField.undo)
            #expect(field.tally(kind.rawValue) == RCTally(inserted: 1, takenBack: 1), "the rest came in: \(field.store.counts)")
        }
    }

    @Test(arguments: RCState.allCases)
    func inEveryStateOnlyAVersionPutInCounts(_ state: RCState) async throws {
        try await RCField.inEnglish { field in
            try state.reach(field)
            #expect(field.nothingStored, "\(field.store.counts)")
            field.host.press(state.pickKey)
            let putIn = (KRRig.versions + RCField.replies + [RCField.corrected]).contains(field.host.document)
            try #require(putIn || !RCState.pickable.contains(state), "the premise: a version went in: \(field.host.document)")
            let name = state == .furtherRoundOfReply ? "reply" : "improve"
            #expect(field.tally(name) == RCTally(inserted: putIn ? 1 : 0), "\(field.store.counts)")
            field.host.press(RCField.undo)
            #expect(field.tally(name) == RCTally(inserted: putIn ? 1 : 0, takenBack: putIn ? 1 : 0), "⌘Z: \(field.store.counts)")
        }
    }

    @Test(arguments: [("1", 1), ("0", 0)])
    func whatWasPickedCountsNotWhatItSays(_ digit: String, _ inserted: Int) async throws {
        try await RCField.inEnglish { field in
            try field.askReply(["say yes", "Yes, that works."])
            let one = try #require(field.host.composer.choices.first { $0.label == "1" })
            try #require(one.text == "say yes" && one.kind != .original, "the premise: the AI wrote the user's own text: \(one)")
            field.host.type(digit)
            try #require(field.host.document == "say yes")
            field.host.press(RCField.undo)
            #expect(field.tally("reply") == RCTally(inserted: inserted, takenBack: inserted), "\(field.store.counts)")
        }
    }

    @Test(arguments: RCKind.allCases)
    func aResultOpenedAgainCountsEachTimeItIsPutIn(_ kind: RCKind) async throws {
        try await RCField.inEnglish { field in
            try field.ask(kind)
            try field.reopen(kind)
            field.host.press(FakeHost.escape)
            #expect(field.nothingStored, "opened and closed: \(field.store.counts)")
            for times in 1...2 {
                try field.reopen(kind)
                field.host.press(RCField.one)
                try #require(field.host.document == kind.versions[0], "the premise: \(field.host.document)")
                #expect(field.tally(kind.rawValue) == RCTally(inserted: times, takenBack: times - 1), "\(field.store.counts)")
                field.host.press(RCField.undo)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: times, takenBack: times), "⌘Z: \(field.store.counts)")
            }
        }
    }

    enum NoPick: String, CaseIterable, Sendable {
        case escape, ownText, clickOnOwnText, asTyped, blur, anotherApp, clickElsewhere, commit

        func end(_ field: RCField) throws {
            switch self {
            case .escape: for _ in 0..<2 { field.host.press(FakeHost.escape) }
            case .ownText: field.host.press(RCField.zero)
            case .clickOnOwnText: try field.click { $0.label == "0" }
            case .asTyped: field.host.press(RCField.shiftEnter)
            case .blur: field.rig.leaveAndComeBack()
            case .anotherApp: field.leave(to: RCField.otherApp)
            case .clickElsewhere: field.host.send(.pointerDown)
            case .commit: field.host.send(.commit)
            }
        }
    }

    @Test(arguments: RCKind.allCases, NoPick.allCases)
    func anythingButAPickCountsNothing(_ kind: RCKind, _ way: NoPick) async throws {
        guard kind == .reply || way != .asTyped else { return }
        try await RCField.inEnglish { field in
            try field.ask(kind)
            try way.end(field)
            try #require(!field.onScreen, "the premise: the result is gone")
            field.host.press(RCField.undo)
            #expect(field.nothingStored, "\(field.store.counts)")
        }
    }

    enum Part: String, CaseIterable, Sendable { case partOfAVersion, wholeVersion, wholeOfTheUsersOwn, partOfAnAnswer }

    @Test(arguments: Part.allCases)
    func aSelectedPartOfTheConversationPutInCountsNothing(_ part: Part) async throws {
        try await RCField.inEnglish { field in
            try ask(part == .partOfAnAnswer ? .question : .improve, field)
            let text = switch part {
            case .partOfAVersion: try field.select(6) { $0.label == "1" }
            case .wholeVersion: try field.select(nil) { $0.label == "1" }
            case .wholeOfTheUsersOwn: try field.select(nil) { $0.label == "0" }
            case .partOfAnAnswer: try field.select(2) { $0.pickable }
            }
            field.host.press(RCField.shiftEnter)
            try #require(field.host.document == text, "the premise: \(field.host.document)")
            field.host.press(RCField.undo)
            #expect(field.nothingStored, "\(field.store.counts)")
        }
    }

    enum NoResult: String, CaseIterable, Sendable { case failed, program, nothingBefore }

    @Test(arguments: NoResult.allCases)
    func whatIsNoAIResultIsNotCounted(_ kind: NoResult) async throws {
        try await RCField.inEnglish { field in
            if kind == .failed { RAStubProtocol.enqueue(field.world.server, .status(400)) }
            if kind != .nothingBefore { field.rig.start(kind == .program ? "@shout hello" : "@improve see you at 3", ticket: KRRig.element) }
            field.comeIn(for: 1)
            try #require(field.world.programs == (kind == .program ? 1 : 0), "the premise: the program ran")
            field.host.press(FakeHost.enter)
            field.host.press(RCField.undo)
            #expect(field.nothingStored, "\(field.store.counts)")
        }
    }

    @Test func aResultTypedOutCounts() async throws {
        try await RCField.inEnglish { field in
            field.world.config.appProfiles[RCField.app] = AppProfile(typeOut: true)
            try field.insert()
            #expect(field.host.typedOut == [KRRig.versions[0]] && field.tally() == RCTally(inserted: 1), "\(field.store.counts)")
        }
    }
}
