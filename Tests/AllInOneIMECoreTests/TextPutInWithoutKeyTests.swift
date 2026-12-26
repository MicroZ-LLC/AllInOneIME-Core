import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TextPutInWithoutKeyTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic

    static let result = "Meeting at ten"

    private func filled(_ field: Magic.Field, trigger: String, kind: Box.Kind) throws -> (typist: Box.Typist, asks: ArraySlice<Box.Ask>) {
        let typist = try Box.typist(field, trigger: trigger, in: kind)
        if kind != .neither { Box.answer(0, try Box.asked(by: .focus, in: typist), in: typist) }
        typist.host.send(.passwordField(false, focus: typist.host.session.fieldSession))
        let before = typist.host.caretOffsetReads.count
        typist.host.document = Self.result
        typist.host.send(.textPutInWithoutKey)
        return (typist, typist.host.caretOffsetReads.dropFirst(before))
    }

    @Test(arguments: Box.reads, Box.Kind.allCases)
    func behindAResultPutInWithoutAKeyTheMagicKeyTypesItself(field: Magic.Field, kind: Box.Kind) throws {
        for trigger in Magic.allTriggers {
            for answered in [false, true] {
                let (typist, asks) = try filled(field, trigger: trigger, kind: kind)
                #expect(asks.count == (kind == .neither ? 0 : 1), "\(field), \(kind.rawValue): asked \(asks.count) reads: \(typist.state)")
                if answered, let ask = asks.last { Box.answer(nil, ask, in: typist) }
                typist.magicKey()
                Box.expect(opens: false, typist, trigger, over: Self.result,
                           "\(field), \(kind.rawValue): a result was put in, the read answered \(answered)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.inTheField)
    func onceTheResultWasSentTheMagicKeyOpensItsList(field: Magic.Field, way: Box.Way) throws {
        for (kind, trigger) in [Box.Kind.browser, .both].flatMap({ kind in Magic.allTriggers.map { (kind, $0) } }) {
            let (typist, asks) = try filled(field, trigger: trigger, kind: kind)
            Box.answer(nil, try #require(asks.last), in: typist)
            Box.answer(0, try Box.asked(by: way, in: typist), in: typist)
            typist.magicKey()
            Box.expect(opens: true, typist, trigger, over: Self.result, "\(field), \(kind.rawValue): \(way.rawValue) sent the result")
        }
    }
}
