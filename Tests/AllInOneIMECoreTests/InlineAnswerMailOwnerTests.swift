import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswerMailOwnerTests {
    typealias Answers = InlineAnswer082

    @Test(arguments: [
        "您发给我的邮箱是", "你发给我的邮箱：", "他给我的邮箱地址是", "您發給我的郵箱是", "你留給我的信箱：", "她告诉我的邮箱是", "你告訴我的郵箱是",
        "你发给我的email是", "你发给我的 email 是", "你发到我的邮箱是", "寄到我的邮箱是", "您发我的邮箱是", "你發我的郵箱是", "寄至我的邮箱是", "The one you sent to my email is", "The code in my email is",
        "The link from my email address is", "What came to my email is", "The problem with my email is", "The password for my email is",
    ])
    func anAddressSomeoneGaveMeIsNotMine(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: [
        "发给我，我的邮箱是", "你告诉我。我的邮箱是", "请发到我的邮箱：", "请寄到我的邮箱地址：", "对，我的邮箱是", "电话和我的邮箱：", "我的邮箱是",
    ])
    func myOwnStillComes(_ before: String) { Answers.expect(before, .mail, Answers.mail) }

    @Test(arguments: ["Write to me, my email is", "Come in, my email is", "I'm Chen and my email is", "My plugin: my email is"])
    func myOwnStillComesInEnglish(_ before: String) { Answers.expect(before, .mail, " " + Answers.mail) }
}
