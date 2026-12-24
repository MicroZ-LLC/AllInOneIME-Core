import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer079OrdinaryTextAcceptanceTests {
    @Test(arguments: [
        "", " ", "你好", "好的，明天见。", "我们下周再聚。", "今天天气很好，我们去公园散步吧", "这个方案我觉得可以", "请在周五前回复",
        "第3章", "一共有5个人", "会议室在 3 楼 305", "订单号 20261222001", "我的电话是 13800138000", "座机 010-62781234",
        "价格是 ¥100", "房租每月 5000 元", "版本 0.7.9", "2026年12月22日", "下午3点开会", "等了3天了", "他三天后来过",
    ])
    func chineseSentences(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }

    @Test(arguments: [
        "Hello world", "Thanks, see you soon.", "I will send you the report", "Let's meet at 3", "Call me at 9",
        "Room 4921 is free", "I have 2 cats", "Chapter 5", "We shipped version 3.5", "iOS 18.2.1", "v1.2.3",
        "192.168.1.1", "+1 415 555 0100", "(415) 555-0100", "Order #123456", "It costs $100", "It was $5 then $7",
        "Page 3 of 10", "Score: 3-5", "Open 24/7", "See RFC 2616", "The year 2026", "COVID-19", "A4 paper", "5G",
    ])
    func englishSentences(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }

    @Test(arguments: [
        "https://example.com", "https://example.com/a?b=1&c=2", "mailto:a@example.com", "/usr/local/lib/python3.12",
        "let count = items.count", "for (int i = 0; i < 10; i++) {", "x = y * 2", "return a + b;", "git checkout -b fix-12",
        "SELECT * FROM t WHERE id = 5", "color: #3355ff;", "npm install left-pad@1.3.0", "a[0] = 1",
    ])
    func urlsAndCode(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }
}
