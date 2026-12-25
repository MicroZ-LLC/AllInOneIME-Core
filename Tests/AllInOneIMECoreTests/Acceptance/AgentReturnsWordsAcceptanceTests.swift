import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsWordsAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    static let nearlyTheSame = [("now here", "nowhere"), ("It is now here.", "It is nowhere."), ("We are all ready", "We are already"),
                                ("10 0 people", "100 people"), ("now\nhere", "now here"), ("now\nhere", "nowhere"),
                                ("- now here\n- done", "- nowhere\n- done"), ("nowhere near", "nowhere"), ("Meet at 10", "Meet at 11"),
                                ("2025. Revenue increased", "2026. Revenue increased"), ("1. one", "2. one"), ("10) Yes", "1) Yes"),
                                ("1. one\n2. two", "1. one\n3. two"), ("Then:\n\n2025. - up", "Then:\n\n2026. - up"),
                                ("Years:\n2025. \nThat's all", "Years:\n2026. \nThat's all")]

    @Test(arguments: nearlyTheSame)
    func wordsLikeAResultThatNeverGotInAreTheUsersAndItIsTold(one: String, other: String) throws {
        for (own, result) in [(one, other), (other, one)] {
            for behind in [false, true] {
                let desk = try Box.asked()
                if behind { desk.leave() }
                desk.writing = .loses
                #expect(desk.finish("a", result))
                if behind { desk.comeBack() }
                desk.type(own)
                desk.look()
                #expect(desk.text == own && !desk.returns.isPut("a"), "\(own.debugDescription) isn't \(result.debugDescription)")
                desk.emptyTheBox()
                for _ in 0..<3 { desk.look() }
                #expect(desk.notified == [result] && desk.text.isEmpty && desk.returns.isEmpty, "told once, and not put over again")
            }
        }
    }

    @Test(arguments: nearlyTheSame)
    func wordsLikeAResultTheBoxRefusedDoNotStandForIt(one: String, other: String) throws {
        for (own, result) in [(one, other), (other, one)] {
            let desk = try Box.asked()
            desk.writing = .refuses
            #expect(desk.finish("a", result))
            desk.writing = .takes
            desk.type(own)
            desk.look()
            #expect(desk.text == own && desk.puts.isEmpty && !desk.returns.isPut("a"))
            #expect(desk.returns.ids == ["a"], "\(own.debugDescription) isn't \(result.debugDescription)")
            desk.emptyTheBox()
            desk.look()
            #expect(desk.text == result && desk.puts.count == 1 && desk.notified.isEmpty)
        }
    }

    static let shownDifferently = [
        ("First.\n\nSecond line.", "First.\nSecond line.\n"), ("First.\nSecond line.", "First.\n\n\nSecond line.\n\u{FEFF}"),
        ("Two  spaces\there", "Two spaces here"), ("See you at ten", "See you\u{A0} at  ten "), ("now here", " now   here\n"),
        ("nowhere", "\u{FEFF}nowhere\n"), ("It is done", "\u{FEFF}It \u{200B}is do\u{2060}ne\u{200B}\n"), ("It is done", "It \u{200B} is done"),
        ("Thanks \u{2764}\u{FE0F}", "Thanks \u{2764}"), ("Thanks \u{2764}", "Thanks \u{2764}\u{FE0F}"),
        ("- one\n- two", "• one\n• two"), ("- one\n- two", "one\ntwo"), ("- one\n- two", "\u{FEFF}• one\n\u{FEFF}• two\n"),
        ("* one\n  * two", "• one\n    ◦ two"), ("1. one\n2. two", "one\ntwo"), ("one\ntwo", "1. one\n2. two"), ("one", "• one"),
        ("1. one\n2. two", "1. one\ntwo"), ("1. one\n2. two", "1) one\n2) two"), ("2025. Revenue increased", "Revenue increased"),
        ("2025. Revenue increased", "2025.  Revenue increased\n"),
        ("First:\n\n- now here\n- then there", "First:\n•  now here\n\n•  then there\n"),
    ]

    @Test(arguments: shownDifferently)
    func aResultSlackShowsDifferentlyIsIn(result: String, shown: String) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.writing = .shows(shown)
            #expect(desk.finish("a", result))
            desk.look()
            #expect(desk.returns.isPut("a") || desk.returns.isEmpty, "\(shown.debugDescription), behind: \(behind)")
            desk.comeBack()
            desk.emptyTheBox()
            for _ in 0..<3 { desk.look() }
            #expect(desk.text.isEmpty && desk.tries.count == 1 && desk.returns.isEmpty, "sent, so it doesn't come back")
            #expect(desk.notified.isEmpty, "\(shown.debugDescription) is the result, behind: \(behind)")
        }
    }
}
