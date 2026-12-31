import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum RCTold: String, CaseIterable, Sendable {
    case secure, secureNotRead, nothingReadButSecure
    case fieldSecure, fieldSecureNotRead, fieldSecureNothingRead, fieldSecureReadAlone, fieldSecureAndTheRestFollows, fieldSecureAndUnknown
    case secureFieldOfAnotherApp, secureFieldOfAnotherAppNotRead, noAIApp, noAIAppNothingRead

    func context(_ field: RCField) -> FieldContext {
        var context = field.host.context
        switch self {
        case .secure, .secureNotRead, .nothingReadButSecure: context.secure = true
        case .secureFieldOfAnotherApp, .secureFieldOfAnotherAppNotRead: context.field = FieldInfo(app: RCField.otherApp, secure: true)
        case .noAIApp, .noAIAppNothingRead: context.field = FieldInfo(app: RCField.noAIApp)
        default: context.field = FieldInfo(app: RCField.app, secure: true)
        }
        switch self {
        case .secureNotRead, .fieldSecureNotRead, .secureFieldOfAnotherAppNotRead: context.read.remove(.secure)
        case .nothingReadButSecure, .fieldSecureNothingRead, .noAIAppNothingRead: context.read = []
        case .fieldSecureReadAlone: context.read = [.secure]
        case .fieldSecureAndTheRestFollows: (context.read, context.passwordFieldFollows) = ([.secure], true)
        case .fieldSecureAndUnknown: context.passwordFieldUnknown = true
        default: break
        }
        return context
    }
}

struct RCSignal: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var come: @Sendable (RCField) -> Void

    init(_ name: String, _ come: @escaping @Sendable (RCField) -> Void) { (testDescription, self.come) = (name, come) }

    static func carried(_ name: String, _ context: @escaping @Sendable (RCField) -> FieldContext) -> [RCSignal] {
        [RCSignal(name + ", a key") { $0.host.press(RCField.undo, with: context($0)) },
         RCSignal(name + ", a modifier key") { $0.host.send(.modifiers(RCField.shiftDown, context($0))) },
         RCSignal(name + ", a field read") { $0.host.send(.field(context($0), id: 0, focus: $0.focus)) },
         RCSignal(name + ", a field read with no focus") { $0.host.send(.field(context($0), id: 0, focus: nil)) }]
    }

    static func secureInput(_ name: String, _ between: @escaping @Sendable (RCField) -> Void) -> RCSignal {
        RCSignal("secure input on and off, " + name) { field in
            field.world.secure = true
            between(field)
            field.world.secure = false
        }
    }

    static let contexts = RCTold.allCases.flatMap { told in carried(told.rawValue) { told.context($0) } }
    static let focuses = [
        RCSignal("focus on a secure field") { $0.host.send(.focus(FieldInfo(app: RCField.app, secure: true))) },
        RCSignal("focus on another app's secure field") { $0.host.send(.focus(FieldInfo(app: RCField.otherApp, secure: true))) },
        RCSignal("focus on a No AI app") { $0.host.send(.focus(FieldInfo(app: RCField.noAIApp))) },
    ]
    static let others = [
        RCSignal("told a password field") { $0.host.send(.passwordField(true, focus: $0.focus)) },
        secureInput("a modifier key") { $0.host.send(.modifiers(RCField.shiftDown, $0.host.context)) },
        secureInput("a scroll") { $0.host.send(.scroll(0)) },
        secureInput("a field read") { $0.host.send(.field($0.host.context, id: 0, focus: $0.focus)) },
    ]
    static let all = contexts + focuses + others

    static let ordinary = carried("an ordinary field") { $0.context(ofApp: RCField.app) }.dropFirst()
        + [RCSignal("focus on another ordinary app") { $0.host.send(.focus(FieldInfo(app: RCField.otherApp))) }]
}

struct ResultCountsPrivateAcceptanceTests {
    @Test(arguments: RCSignal.all)
    func aResultOnScreenWhenAnEventCallsItsPlacePrivateIsNeverCounted(_ signal: RCSignal) async throws {
        for (kind, way, comesBack) in [(RCKind.improve, RCPick.key, false), (.improve, .click, true), (.reply, .key, true), (.reply, .click, false)] {
            try await RCField.inEnglish { field in
                try field.ask(kind)
                signal.come(field)
                if comesBack { field.focusOrdinaryFieldWithNoBlur() }
                if field.onScreen, way == .key { field.host.press(RCField.one, with: field.context(ofApp: RCField.app)) }
                if field.onScreen, way == .click { try field.click { $0.label == "1" } }
                #expect(field.nothingStored, "\(kind), \(way): \(field.store.counts)")
                field.host.press(RCField.undo, with: field.context(ofApp: RCField.app))
                #expect(field.nothingStored, "\(kind), \(way), ⌘Z: \(field.store.counts)")
            }
        }
    }

    @Test(arguments: RCSignal.all)
    func aPendingCommandZIsForgottenWhenAnEventCallsThePlacePrivate(_ signal: RCSignal) async throws {
        for comesBack in [false, true] {
            try await RCField.inEnglish { field in
                try field.insert()
                signal.come(field)
                if comesBack { field.focusOrdinaryFieldWithNoBlur() }
                field.host.press(RCField.undo, with: field.context(ofApp: RCField.app))
                #expect(field.tally() == RCTally(inserted: 1), "came back \(comesBack): \(field.store.counts)")
                field.leave(to: RCField.app)
                try field.insert()
                field.host.press(RCField.undo)
                #expect(field.tally() == RCTally(inserted: 2, takenBack: 1), "the next result: \(field.store.counts)")
            }
        }
    }

    @Test(arguments: RCSignal.ordinary, RCKind.allCases)
    func anEventInAnOrdinaryPlaceKeepsTheCounts(_ signal: RCSignal, _ kind: RCKind) async throws {
        for way in RCPick.allCases {
            try await RCField.inEnglish { field in
                try field.ask(kind)
                signal.come(field)
                field.focusOrdinaryFieldWithNoBlur()
                try field.pick(way, of: kind)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "\(field.store.counts)")
                signal.come(field)
                field.focusOrdinaryFieldWithNoBlur()
                field.host.press(RCField.undo)
                #expect(field.tally(kind.rawValue) == RCTally(inserted: 1, takenBack: 1), "⌘Z: \(field.store.counts)")
            }
        }
    }

    @Test(arguments: RCKind.allCases, RCTold.allCases)
    func aPickWhoseOwnContextCallsItsPlacePrivateCountsNothing(_ kind: RCKind, _ told: RCTold) async throws {
        try await RCField.inEnglish { field in
            try field.ask(kind)
            field.host.press(RCField.one, with: told.context(field))
            field.focusOrdinaryFieldWithNoBlur()
            field.host.press(RCField.undo)
            #expect(field.nothingStored, "\(field.store.counts)")
        }
    }

    enum Place: String, CaseIterable, Sendable {
        case secureInput, passwordField, noAI

        func turn(_ field: RCField) {
            switch self {
            case .secureInput: field.world.secure = true
            case .passwordField:
                field.host.passwordField = true
                field.host.send(.passwordField(true, focus: field.focus))
            case .noAI: field.world.config.appProfiles[RCField.app] = AppProfile(noAI: true)
            }
        }
    }

    @Test(arguments: RCState.allCases, Place.allCases)
    func inAPrivatePlaceNothingCountsInAnyState(_ state: RCState, _ place: Place) async throws {
        try await RCField.inEnglish { field in
            try state.reach(field)
            place.turn(field)
            field.host.press(state.pickKey)
            field.comeIn(for: 0.05)
            field.host.press(RCField.undo)
            #expect(field.nothingStored, "\(field.store.counts)")
        }
    }

    @Test(arguments: RCKind.allCases, Place.allCases)
    func inAPrivatePlaceAClickAndCommandZCountNothing(_ kind: RCKind, _ place: Place) async throws {
        try await RCField.inEnglish { field in
            try field.ask(kind)
            place.turn(field)
            if field.onScreen { try field.click { $0.label == "1" } }
            #expect(field.nothingStored, "\(field.store.counts)")
        }
        try await RCField.inEnglish { field in
            try field.insert(kind)
            place.turn(field)
            field.host.press(RCField.undo)
            #expect(field.tally(kind.rawValue) == RCTally(inserted: 1), "\(field.store.counts)")
        }
    }
}
