import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteCheckTimeElsewhereAcceptanceTests {
    typealias Pair = RewriteCheckReviewAcceptanceTests.Pair
    typealias Changed = RewriteCheckReviewAcceptanceTests.Changed

    static let changedBesideTheSameDigits: [Changed] = [
        Changed("Room 4 at 3pm for 3 people.", "Room 4 at 4pm for 3 people.", "3pm", "4pm"),
        Changed("5号发第3版和第5版", "3号发第3版和第5版", "5号", "3号"),
        Changed("5 units and 6 parts on the 5th", "5 units and 6 parts on the 6th", "5th", "6th"),
        Changed("5日交第3稿和第5稿", "3日交第3稿和第5稿", "5日", "3日"),
        Changed("下午3点看第3章和第4章", "下午4点看第3章和第4章", "3点", "4点"),
        Changed("10号上线第10版和第11版", "11号上线第10版和第11版", "10号", "11号"),
        Changed("版本3和版本4，3点发", "版本3和版本4，4点发", "3点", "4点"),
        Changed("第6版6号发，第7版另定", "第6版7号发，第7版另定", "6号", "7号"),
        Changed("五点看第五章和第六章", "六点看第五章和第六章", "五点", "六点"),
        Changed("8日交第8章和第9章", "9日交第8章和第9章", "8日", "9日"),
        Changed("Call at 9am about the 9 open bugs and 10 tasks.", "Call at 10am about the 9 open bugs and 10 tasks.",
                "9am", "10am"),
        Changed("Flight 7 boards at 6pm, seat 6, gate 7.", "Flight 7 boards at 7pm, seat 6, gate 7.", "6pm", "7pm"),
        Changed("Send 12 copies to 15 people by the 12th.", "Send 12 copies to 15 people by the 15th.", "12th", "15th"),
        Changed("Lunch at 1pm on floor 1 with 2 guests.", "Lunch at 2pm on floor 1 with 2 guests.", "1pm", "2pm"),
        Changed("We ship 20 boxes on the 20th; invoice 21 follows.", "We ship 20 boxes on the 21st; invoice 21 follows.",
                "20th", "21st"),
        Changed("Meet me at 5 o'clock with 5 chairs and 2 tables.", "Meet me at 2 o'clock with 5 chairs and 2 tables.",
                "5 o", "2 o"),
        Changed("Due on the 3rd: chapters 3 and 4.", "Due on the 4th: chapters 3 and 4.", "3rd", "4th"),
    ]

    @Test(arguments: changedBesideTheSameDigits)
    func aChangedTimeOrDateWarnsThoughItsDigitsStandElsewhere(_ row: Changed) {
        for (original, rewrite) in [(row.original, row.rewrite), (row.rewrite, row.original)] {
            let warnings = RewriteCheck.compare(original: original, rewrite: rewrite).warnings
                .filter { $0.kind == .time || $0.kind == .date }
            let said = warnings.map { "\($0.before ?? "") \($0.after ?? "")" }.joined(separator: " ")
            #expect(row.mentions.contains { said.localizedCaseInsensitiveContains($0) },
                    "\(original) → \(rewrite): \(warnings)")
        }
    }

    static let harmlessBesideTheSameDigits: [Pair] = [
        Pair("Room 4 at 3pm for 3 people.", "Room 4 at 3 PM for 3 people."),
        Pair("5号发第3版和第5版", "5日发第3版和第5版"),
        Pair("3点开会，来3个人", "三点开会，来3个人"),
        Pair("Room 4 at 3pm for 3 people.", "For 3 people: room 4 at 3pm."),
        Pair("Due on the 5th: 5 pages.", "5 pages, due on the 5th."),
        Pair("下午3点开第3次会", "下午三点开第3次会"),
        Pair("下午3点开会，3个部门参加", "15:00开会，3个部门参加"),
        Pair("5号交，共5页", "5日交，共5页"),
        Pair("第3版在3号发", "第3版在3日发"),
        Pair("Come at 3pm, table 3.", "Come at 3 PM, table 3."),
    ]

    @Test(arguments: harmlessBesideTheSameDigits)
    func theSameTimeOrDateRewrittenBesideTheSameDigitsStaysQuiet(_ pair: Pair) {
        RewriteCheckReviewAcceptanceTests.quiet(pair)
    }
}
