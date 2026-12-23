import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteCheckSignAndRangeAcceptanceTests {
    typealias Pair = RewriteCheckReviewAcceptanceTests.Pair
    typealias Changed = RewriteCheckReviewAcceptanceTests.Changed

    static let changedSigns: [Changed] = [
        Changed("零下5度", "5度", "5"), Changed("-5度", "5度", "5"), Changed("minus 5", "5", "5"),
        Changed("It is minus 5 outside.", "It is 5 outside.", "5"), Changed("今晚零下5度，注意保暖", "今晚5度，注意保暖", "5"),
    ]

    @Test(arguments: changedSigns)
    func aDroppedOrAddedMinusSignWarns(_ row: Changed) {
        RewriteCheckReviewAcceptanceTests.warns(row)
        RewriteCheckReviewAcceptanceTests.warns(Changed(row.rewrite, row.original, "5"))
    }

    static let sameSigns: [Pair] = [
        Pair("-5度", "零下五度"), Pair("-5度", "零下5度"), Pair("It is minus 5 outside.", "It is -5 outside."),
    ]

    @Test(arguments: sameSigns)
    func theSameNegativeNumberWrittenAnotherWayStaysQuiet(_ pair: Pair) { RewriteCheckReviewAcceptanceTests.quiet(pair) }

    static let dashesThatAreNoMinus: [Pair] = [
        Pair("- 5 apples\n- 3 pears", "5 apples, 3 pears"), Pair("- 5个苹果\n- 3个梨", "5个苹果，3个梨"),
        Pair("- 5个人参加\n- 会议室 B", "5个人参加，会议室 B"), Pair("3-5天", "3到5天"), Pair("3-5", "3～5"),
        Pair("3-5 days", "3 to 5 days"), Pair("3 - 5 days", "3-5 days"), Pair("Pages 3-5", "Pages 3 – 5"),
        Pair("需要3-5天", "需要3天到5天"),
    ]

    @Test(arguments: dashesThatAreNoMinus)
    func aListDashOrARangeIsNoMinusSign(_ pair: Pair) { RewriteCheckReviewAcceptanceTests.quiet(pair) }

    static let changedSkippingRanges: [Changed] = [
        Changed("三五天", "七八天", "三五", "七八"), Changed("三五个人", "五六个人", "三五", "五六"),
        Changed("三五天能好", "七八天能好", "三五", "七八"), Changed("来了三五个人", "来了五六个人", "三五", "五六"),
    ]

    @Test(arguments: changedSkippingRanges)
    func aChangedRangeThatSkipsANumberWarns(_ row: Changed) {
        RewriteCheckReviewAcceptanceTests.warns(row)
        RewriteCheckReviewAcceptanceTests.warns(Changed(row.rewrite, row.original, row.mentions[0], row.mentions[1]))
    }

    static let sameSkippingRanges: [Pair] = [
        Pair("三五天", "3到5天"), Pair("三五天", "3-5天"), Pair("三五个人", "3到5个人"), Pair("三五个人", "三到五个人"),
        Pair("大概三五天", "大概3到5天"), Pair("三五天", "大约三五天"),
    ]

    @Test(arguments: sameSkippingRanges)
    func aRangeThatSkipsANumberKeptNeverWarns(_ pair: Pair) { RewriteCheckReviewAcceptanceTests.quiet(pair) }
}
