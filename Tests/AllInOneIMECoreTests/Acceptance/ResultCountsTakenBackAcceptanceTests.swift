import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ResultCountsTakenBackAcceptanceTests {
    @Test(arguments: [KRRig.element, nil])
    func aSecondCommandZAddsNothingAndTheNextResultHasItsOwn(_ ticket: FieldTicket?) async throws {
        try await RCField.inEnglish { field in
            for times in 1...2 {
                try field.insert(ticket: ticket)
                for _ in 0..<2 { field.host.press(RCField.undo) }
                #expect(field.tally() == RCTally(inserted: times, takenBack: times), "\(field.store.counts)")
            }
        }
    }

    @Test(arguments: [RCField.letter, KRRig.delete, FakeHost.escape, FakeHost.right, RCField.copy, RCField.redo, RCField.controlZ])
    func anotherKeyFirstAddsNothing(_ key: KeyEvent) async throws {
        try await RCField.inEnglish { field in
            try field.insert()
            field.host.press(key)
            field.host.press(RCField.undo)
            #expect(field.tally() == RCTally(inserted: 1), "\(field.store.counts)")
        }
    }

    enum OtherText: String, CaseIterable, Sendable { case clickOnATasksResult, putInWithNoKey, clickInTheClipboardList }

    @Test(arguments: OtherText.allCases)
    func otherTextPutInSinceAddsNothing(_ other: OtherText) async throws {
        try await RCField.inEnglish { field in
            field.host.clipboardHistory = [ClipboardHistoryItem(text: "copied before", copiedAt: field.host.clipboardNow)]
            field.host.keepClipboardHistory()
            try field.insert()
            let document = field.host.document
            switch other {
            case .clickOnATasksResult:
                field.host.showAgentResult(AgentResult(title: "Task", text: "Done by a task."))
                field.host.send(.pick(0))
            case .putInWithNoKey:
                field.host.document += "Heard."
                field.host.send(.textPutInWithoutKey)
            case .clickInTheClipboardList:
                field.host.press(FakeHost.controlV)
                field.host.send(.pick(0))
            }
            try #require(field.host.document != document, "the premise: other text went in: \(field.host.document)")
            field.host.press(RCField.undo)
            #expect(field.tally() == RCTally(inserted: 1), "\(field.store.counts)")
        }
    }

    @Test(arguments: [(30.0, 1), (30.5, 0), (3_600.0, 0)])
    func commandZCountsOnlyWithinThirtySeconds(_ seconds: TimeInterval, _ takenBack: Int) async throws {
        #expect(ResultCountStore.undoWindow == 30)
        try await RCField.inEnglish { field in
            try field.insert()
            field.world.now += seconds
            field.host.press(RCField.undo)
            #expect(field.tally() == RCTally(inserted: 1, takenBack: takenBack), "\(field.store.counts)")
        }
    }

    enum Since: String, CaseIterable, Sendable { case commandKeyDown, sameApp, throughAnotherApp, anotherApp, unknownApp }

    @Test(arguments: Since.allCases)
    func theNextKeyInTheSameAppCounts(_ since: Since) async throws {
        try await RCField.inEnglish { field in
            try field.insert()
            switch since {
            case .commandKeyDown:
                let down = ModifierChange(key: .modifier(.command, .left), modifiers: [.command, .leftCommand], timestamp: 1)
                field.host.send(.modifiers(down, field.host.context))
            case .sameApp: field.rig.leaveAndComeBack()
            case .throughAnotherApp:
                field.leave(to: RCField.otherApp)
                field.leave(to: RCField.app)
            case .anotherApp: field.leave(to: RCField.otherApp)
            case .unknownApp: field.leave(to: nil)
            }
            field.host.press(RCField.undo)
            let same = since != .anotherApp && since != .unknownApp
            #expect(field.tally() == RCTally(inserted: 1, takenBack: same ? 1 : 0), "\(field.store.counts)")
            if !same { field.leave(to: RCField.app) }
            field.host.press(RCField.undo)
            #expect(field.tally() == RCTally(inserted: 1, takenBack: same ? 1 : 0), "a second one: \(field.store.counts)")
        }
    }

    @Test(arguments: [RCField.app, RCField.otherApp, nil])
    func commandZIsInTheAppItsOwnContextNames(_ app: String?) async throws {
        try await RCField.inEnglish { field in
            try field.insert()
            field.host.press(RCField.undo, with: field.context(ofApp: app))
            #expect(field.tally() == RCTally(inserted: 1, takenBack: app == RCField.app ? 1 : 0), "\(field.store.counts)")
        }
    }

    @Test(arguments: RCKind.allCases, [nil, RCField.app])
    func aResultPutInInAnUnknownAppHasNoCommandZ(_ kind: RCKind, _ goingTo: String?) async throws {
        for leaves in [false, true] {
            try await RCField.inEnglish { field in
                field.host.app = nil
                try field.insert(kind)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "\(field.store.counts)")
                if leaves { field.leave(to: goingTo) }
                field.host.press(RCField.undo)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "⌘Z: \(field.store.counts)")
            }
        }
    }
}
