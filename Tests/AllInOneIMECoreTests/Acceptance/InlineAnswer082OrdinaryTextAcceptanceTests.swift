import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer082OrdinaryTextAcceptanceTests {
    @Test(arguments: [
        "", " ", "你好", "好的，明天见。", "今天天气很好，我们去公园散步吧", "请在周五前回复", "第3章", "一共有5个人", "会议室在 3 楼 305", "订单号 20261229001",
        "我的电话是 13800138000", "座机 010-62781234", "价格是 ¥100", "房租每月 5000 元", "版本 0.8.2", "2026年12月29日", "下午3点开会", "我们三个人分头行动",
        "打车去公司", "他的折扣是多少", "美元涨了", "我在美国", "链接已发", "邮箱已经换了", "中秋节快乐", "国庆去哪玩", "大写的人", "三人行必有我师",
    ])
    func chineseSentences(_ before: String) { InlineAnswer082.nothingInAnySetting(before) }

    @Test(arguments: [
        "Hello world", "Thanks, see you soon.", "I will send you the report", "Let's meet at 3", "Call me at 9", "Room 4921 is free",
        "I have 2 cats", "We shipped version 3.5", "iOS 18.2.1", "+1 415 555 0100", "(415) 555-0100", "Order #123456", "It costs $100",
        "Page 3 of 10", "Score: 3-5", "Open 24/7", "The year 2026", "COVID-19", "I can try", "We split the bill", "It is 5 to 9",
        "Christmas is coming", "Please link", "Send me an email", "I am off to bed", "a couple of ways", "10 of us", "One of 200",
        "Can I have all", "Try 3 ways", "Take 5",
    ])
    func englishSentences(_ before: String) { InlineAnswer082.nothingInAnySetting(before) }

    @Test(arguments: [
        "https://example.com", "https://example.com/a?b=1&c=2", "https://example.com/?price=300USD", "mailto:a@example.com",
        "/usr/local/lib/python3.12", "let count = items.count", "for (int i = 0; i < 10; i++) {", "x = y % 2", "return a + b;",
        "git checkout -b fix-12", "SELECT * FROM t WHERE id = 5", "color: #3355ff;", "npm install left-pad@1.3.0", "a[0] = 1",
        "let link = \"\"", "const usd = 300", "width: 100%", "case .link:x", "12:30:45", "2026-12-29 09:30",
    ])
    func urlsCodeAndDates(_ before: String) { InlineAnswer082.nothingInAnySetting(before) }
}
