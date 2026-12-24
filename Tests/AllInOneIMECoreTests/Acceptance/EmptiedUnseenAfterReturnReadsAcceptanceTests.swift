import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenAfterReturnReadsAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic

    static let passwordManager = "com.1password.1password"
    static let ofTheText: [(name: String, part: FieldContext.Parts)] = [
        ("the selected range", .selectedRange), ("the selection", .selection), ("the character before the caret", .beforeCaret), ("the text", .text),
    ]

    private func readsNothingOfTheText(_ typist: Box.Typist, _ said: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for way in Box.Way.keys {
            let read = typist.host.context(wantedFor: try #require(way.key)).read
            for (name, part) in Self.ofTheText {
                #expect(!read.contains(part), "\(said): \(way.rawValue) reads \(name)", sourceLocation: sourceLocation)
            }
        }
    }

    @Test(arguments: Box.reads, [Box.Kind.neither, .webView])
    func inAnotherAppAReturnReadsNoMoreThanBefore(field: Magic.Field, kind: Box.Kind) throws {
        for input in Magic.inputs {
            let said = "\(field), \(input), \(kind.rawValue)"
            try readsNothingOfTheText(try Box.typist(field, input: input, in: kind), "\(said), an empty field")
            try readsNothingOfTheText(try Box.typist(field, input: input, there: Box.sent, in: kind), "\(said), text was there")
            let typist = try Box.written(field, input: input, before: .enter, in: kind)
            try readsNothingOfTheText(typist, "\(said), text written")
            try AfterReturn.handOn(.enter, in: typist)
            try readsNothingOfTheText(typist, "\(said), after ⏎")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func inAnotherAppTheMagicKeyTypesItselfAfterReturn(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try AfterReturn.returned(field, trigger: trigger, input: input, by: way, in: .neither)
                AfterReturn.typesItself(typist, trigger, input, said: "\(field), \(input), neither kind: \(way.rawValue)")
            }
        }
        let there = try Box.typist(field, there: Box.sent, in: .neither)
        try AfterReturn.handOn(way, in: there)
        AfterReturn.typesItself(there, said: "\(field), neither kind: text was there, \(way.rawValue)")
    }

    @Test(arguments: [Magic.Field.terminal, .terminalMacReads])
    func inATerminalAReturnReadsNothing(field: Magic.Field) throws {
        for input in Magic.inputs {
            let typist = try Box.typist(field, input: input)
            try readsNothingOfTheText(typist, "\(field), \(input), an empty line")
            typist.type("3")
            try readsNothingOfTheText(typist, "\(field), \(input), 3 typed")
        }
    }

    @Test(arguments: Box.reads)
    func inAPasswordManagerAReturnReadsNothing(field: Magic.Field) throws {
        let typist = try Box.typist(field, there: Box.sent)
        typist.host.session.services.emptiedUnseen = { _ in true }
        typist.host.send(.blur)
        typist.host.app = Self.passwordManager
        typist.host.focus()
        try readsNothingOfTheText(typist, "\(field): \(Self.passwordManager)")
        typist.type("a")
        try readsNothingOfTheText(typist, "\(field): \(Self.passwordManager), a typed")
    }

    @Test(arguments: Box.reads, AfterReturn.kinds)
    func inAPasswordFieldAReturnReadsNothing(field: Magic.Field, kind: Box.Kind) throws {
        let found = try Box.typist(field, there: Box.sent, in: kind)
        found.host.passwordField = true
        found.host.focus()
        found.host.send(.passwordField(true, focus: found.host.session.fieldSession))
        try readsNothingOfTheText(found, "\(field), \(kind.rawValue): Accessibility found a password field")

        let told = try Box.typist(field, there: Box.sent, in: kind)
        told.host.passwordField = true
        told.host.send(.blur)
        told.host.send(.focus(FieldInfo(app: told.host.app, terminal: false, secure: true)))
        try readsNothingOfTheText(told, "\(field), \(kind.rawValue): the focus told a password field")
    }

    @Test(arguments: Box.reads, AfterReturn.kinds)
    func withSecureInputOnAReturnReadsNothing(field: Magic.Field, kind: Box.Kind) throws {
        let byKey = try Box.typist(field, there: Box.sent, in: kind)
        byKey.host.secure = true
        try readsNothingOfTheText(byKey, "\(field), \(kind.rawValue): the key tells secure input")

        let byService = try Box.typist(field, there: Box.sent, in: kind)
        byService.host.session.services.secureInputActive = { true }
        try readsNothingOfTheText(byService, "\(field), \(kind.rawValue): secure input is on")
    }
}
