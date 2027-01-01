import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct RCLateAnswer: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var come: @Sendable (RCField, Int) -> Void

    init(_ name: String, _ come: @escaping @Sendable (RCField, Int) -> Void) { (testDescription, self.come) = (name, come) }

    static let all = RCTold.allCases.map { told in
        RCLateAnswer("a field read, " + told.rawValue) { $0.host.send(.field(told.context($0), id: 0, focus: $1)) }
    } + [
        RCLateAnswer("a password field") { $0.host.send(.passwordField(true, focus: $1)) },
        RCLateAnswer("an unknown field") { $0.host.send(.passwordField(nil, focus: $1)) },
        RCLateAnswer("the text before the run") { $0.host.send(.beforeRun("ab", id: 0, focus: $1)) },
        RCLateAnswer("the caret's offset") { $0.host.send(.caretOffset(0, id: 0, focus: $1)) },
        RCLateAnswer("the conversation") { $0.host.send(.conversation(ConversationRead(title: "Wei", before: "see you"), focus: $1)) },
    ]
}

struct ResultCountsAnswersAcceptanceTests {
    @Test(arguments: RCLateAnswer.all)
    func anAnswerAboutAFieldThatWasLeftKeepsTheCounts(_ late: RCLateAnswer) async throws {
        for kind in RCKind.allCases {
            try await RCField.inEnglish { field in
                let left = field.focus
                field.rig.leaveAndComeBack()
                try field.ask(kind)
                try #require(left != field.focus, "the premise: the field was left")
                late.come(field, left)
                field.host.press(RCField.one)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "\(field.store.counts)")
                let putInto = field.focus
                field.rig.leaveAndComeBack()
                for focus in [left, putInto] { late.come(field, focus) }
                field.host.press(RCField.undo)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: 1, takenBack: 1), "⌘Z: \(field.store.counts)")
            }
        }
    }

    enum Asked: String, CaseIterable, Sendable { case beforeTheCommand, byAFocusOnTheResult, byAKeyOnTheResult }

    enum Answer: String, CaseIterable, Sendable {
        case yes, no, unknown

        var told: Bool? {
            switch self {
            case .yes: true
            case .no: false
            case .unknown: nil
            }
        }

        func come(_ field: RCField, for focus: Int) { field.host.send(.passwordField(told, focus: focus)) }
    }

    func untold(_ field: RCField) -> FieldContext {
        var context = field.context(ofApp: RCField.otherApp)
        (context.passwordFieldUnknown, context.passwordFieldFollows) = (true, true)
        return context
    }

    func show(_ kind: RCKind, _ asked: Asked, _ field: RCField) throws {
        if asked == .beforeTheCommand {
            field.host.fieldReadsWait = true
            field.rig.leaveAndComeBack()
        }
        try field.ask(kind)
        field.host.fieldReadsWait = true
        if asked == .byAFocusOnTheResult { field.host.send(.focus(FieldInfo(app: RCField.app))) }
        if asked == .byAKeyOnTheResult { field.host.press(RCField.undo, with: untold(field)) }
        try #require(field.onScreen && field.rig.session.passwordFieldAwaited, "the premise: asked and not answered")
    }

    func pick(_ way: RCPick, _ field: RCField) throws {
        if way == .key { field.host.press(RCField.one) } else { try field.click { $0.label == "1" } }
        try #require(!field.host.document.isEmpty, "the premise: it went in")
    }

    @Test(arguments: Asked.allCases, Answer.allCases)
    func aPickBeforeTheAnswerCountsNothingWhateverItIs(_ asked: Asked, _ answer: Answer) async throws {
        for (kind, way) in [(RCKind.improve, RCPick.key), (.improve, .click), (.reply, .key), (.reply, .click)] {
            try await RCField.inEnglish { field in
                try show(kind, asked, field)
                let focus = field.focus
                try pick(way, field)
                #expect(field.nothingStored, "\(kind), \(way): \(field.store.counts)")
                answer.come(field, for: focus)
                field.host.press(RCField.undo)
                #expect(field.nothingStored, "\(kind), \(way), told, ⌘Z: \(field.store.counts)")
            }
        }
    }

    @Test(arguments: Asked.allCases, Answer.allCases)
    func aPickAfterTheAnswerCountsByIt(_ asked: Asked, _ answer: Answer) async throws {
        for (kind, way) in [(RCKind.improve, RCPick.key), (.improve, .click), (.reply, .key), (.reply, .click)] {
            try await RCField.inEnglish { field in
                try show(kind, asked, field)
                answer.come(field, for: field.focus)
                if answer == .yes, !field.onScreen { return }
                try pick(way, field)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: answer == .yes ? 0 : 1), "\(kind), \(way): \(field.store.counts)")
                field.host.press(RCField.undo)
                let counts = answer == .yes ? 0 : 1
                #expect(field.tally(kind.rawValue) == RCTally(inserted: counts, takenBack: counts), "⌘Z: \(field.store.counts)")
            }
        }
    }

    @Test(arguments: RCKind.allCases)
    func aPickByTheKeyThatAsksCountsNothing(_ kind: RCKind) async throws {
        try await RCField.inEnglish { field in
            try field.ask(kind)
            field.host.fieldReadsWait = true
            field.host.press(RCField.one, with: untold(field))
            field.host.press(RCField.undo, with: untold(field))
            #expect(field.nothingStored, "\(field.store.counts)")
        }
    }

    @Test(arguments: Answer.allCases, [false, true])
    func commandZCountsOnlyAfterTheAnswer(_ answer: Answer, _ answeredFirst: Bool) async throws {
        try await RCField.inEnglish { field in
            try field.insert()
            field.host.fieldReadsWait = true
            field.rig.leaveAndComeBack()
            try #require(field.rig.session.passwordFieldAwaited, "the premise: asked and not answered")
            if answeredFirst { answer.come(field, for: field.focus) }
            field.host.press(RCField.undo)
            let expected = RCTally(inserted: 1, takenBack: answeredFirst && answer != .yes ? 1 : 0)
            #expect(field.tally() == expected, "\(field.store.counts)")
            answer.come(field, for: field.focus)
            field.host.press(RCField.undo)
            #expect(field.tally() == expected, "a second ⌘Z: \(field.store.counts)")
        }
    }
}
