import Foundation
import Testing
@testable import AllInOneIMECore

struct PromiseReminderTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }()

    static func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    static let now = date(22, 10)

    static let vocabulary = PromiseReminder079.vocabulary.merging([
        "tomorrow at 3 p.m.": date(23, 15), "today at 3pm": date(22, 15), "今天下午3点": date(22, 15), "12月23日": date(23), "9点": date(22, 9),
    ]) { first, _ in first }

    static func offer(_ before: String, after: String = "", at now: Date = now) -> PromiseReminder.Offer? {
        let parser = ReminderParser(calendar: calendar) { PromiseReminder079.matches(in: $0, from: vocabulary) }
        return PromiseReminder.offer(before: before, after: after, now: now, calendar: calendar) { parser.parse($0, now: now) }
    }

    @Test(arguments: [
        ("我明天下午3点把报价发给你", "把报价发给你", 23, 15), ("我明天下午3点发给你", "发给你", 23, 15), ("明天下午3点我把报价发给你。", "把报价发给你", 23, 15),
        ("好的，我明天下午3点回复你", "回复你", 23, 15), ("好的 我明天下午3点回复你", "回复你", 23, 15), ("我会在明天下午3点前把合同改好", "把合同改好", 23, 15),
        ("明天下午3点，我把报价发给你", "把报价发给你", 23, 15), ("我把报价发给你，明天下午3点", "把报价发给你", 23, 15), ("我明天下午3点，把报价发给你", "把报价发给你", 23, 15),
        ("别担心，我明天下午3点打电话给他，不急", "打电话给他", 23, 15), ("收到。我明天下午3点再联系你", "联系你", 23, 15), ("我明天下午3点一定会发给你的！", "发给你", 23, 15),
        ("我明天下午3點把報價發給你", "把報價發給你", 23, 15), ("沒問題，我明天下午3點回覆你", "回覆你", 23, 15), ("我會明天下午3點打電話給你", "打電話給你", 23, 15),
        ("I'll send you the quote tomorrow at 3pm", "send you the quote", 23, 15), ("I’ll get back to you tomorrow at 3pm.", "get back to you", 23, 15),
        ("Tomorrow at 3pm I'll send you the quote", "send you the quote", 23, 15), ("Sure, I will call you tomorrow at 3 p.m.", "call you", 23, 15),
        ("I'm going to fix it tomorrow at 3pm", "fix it", 23, 15), ("let me check tomorrow at 3pm", "check", 23, 15),
        ("I'm busy now but I'll send it tomorrow at 3pm", "send it", 23, 15), ("will do it tomorrow at 3pm", "do it", 23, 15),
        ("I'll definitely send it to you tomorrow at 3pm with the invoice", "send it to you with the invoice", 23, 15),
    ]) func aPromiseWithATimeIsOffered(line: String, title: String, day: Int, hour: Int) {
        let offer = Self.offer(line)
        #expect(offer?.title == title && offer?.draft.title == title, "\(line): \(offer?.title ?? "nothing")")
        #expect(offer?.draft.date == Self.date(day, hour), "\(line)")
    }

    @Test(arguments: [
        ("我明天发给你", 23), ("我明天改好", 23), ("我后天回复", 24), ("我周五交报告", 25), ("我今天发给你", 22), ("I'll send it tomorrow", 23),
        ("I'll reply on Friday", 25), ("I'll finish the report by Friday", 25),
    ]) func aDayIsEnough(line: String, day: Int) {
        let offer = Self.offer(line)
        #expect(offer?.draft.due?.day == day && offer?.draft.hasTime == false, "\(line)")
    }

    @Test(arguments: [
        "我明天有空", "我明天生日", "我下周三在上海", "我明天开会", "我明天去北京", "我明天下午3点考试", "我明天回家", "我明天上班", "我明天休息", "我后天出差", "我明天过生日",
        "I'll be out tomorrow", "I'll be there tomorrow at 3pm", "I'll see you tomorrow", "I will be late tomorrow", "I'll have a meeting tomorrow",
        "I'll take tomorrow off", "I'll get back to work tomorrow", "I'll look forward to tomorrow", "let me know tomorrow", "我明天发言", "我明天跟你吃饭", "我明天发布会", "我明天在交大上课", "我明天交流会",
        "我明天能取得好成绩", "I'll test my luck tomorrow", "我上周说明天发给你", "我昨天的报告已经明天发给你", "我は明天発表する", "我明天发给你です", "내일 I'll send it tomorrow",
    ]) func aStateIsNothing(line: String) { #expect(Self.offer(line) == nil, "\(line)") }

    @Test(arguments: [
        "你明天发给我", "他明天下午3点发给你", "她明天发给你", "我们明天发给你", "谁明天发给你", "小王明天发给我", "我同事明天发给你", "我妈明天给你打电话", "我明天让他发给你",
        "我等你明天发给我", "你让我明天发给你", "他说我明天发给你", "他说，我明天发给你", "老板说：我明天发给你", "“我明天发给你”", "他问「我明天发给你", "> 我明天发给你", "小王：我明天发给你",
        "我明天发给你吗", "我明天发给你？", "我明天发给你好不好", "我明天什么时候发给你", "我明天发给你，好吗", "我明天发给你呢", "我明天不发给你", "我明天没法发给你", "我明天可能发给你",
        "如果有空，我明天发给你", "要是来得及我明天发给你", "我明天发给你，如果你要的话", "我昨天发给你了", "我已经发给你了", "我今天发给你了", "我今天给他发了邮件", "我昨天下午3点发给你",
        "我把明天的会议安排发给你", "我给你发明天的安排", "我明天发给你的文件", "我明天的会议改到下午", "我每天下午3点给你打电话", "我马上发给你", "我一会儿发给你", "我发给你", "我稍后回复你",
        "明天下午3点", "明天发给你", "我明天", "我明天下午3点", "他問我明天發給你嗎", "我們明天發給你", "如果有空，我明天發給你", "我明天不發給你",
        "He'll send it tomorrow", "We'll send it tomorrow", "you will send it tomorrow", "He said I'll send it tomorrow", "He said, I'll send it tomorrow",
        "\"I'll send it tomorrow", "I won't send it tomorrow", "I'll not send it tomorrow", "I can't send it tomorrow", "If it works I'll send it tomorrow",
        "I'll send it tomorrow if I can", "If you like, I'll send it tomorrow", "I'll send it tomorrow?", "Will he send it tomorrow", "I sent it yesterday",
        "I'll send you tomorrow's agenda", "I'll send the Friday report", "I'll send you the slides for tomorrow", "I'll send it later", "I'll send it soon",
        "I'll send it", "maybe I'll send it tomorrow", "I think he will call tomorrow", "The will was read tomorrow", "Free will is not free tomorrow",
    ]) func whatIsNoPromiseIsNothing(line: String) {
        #expect(Self.offer(line) == nil, "\(line): \(Self.offer(line)?.title ?? "")")
    }

    @Test func onlyAtTheEndOfTheLineAndOfItsSentence() {
        #expect(Self.offer("我明天发给你", after: "谢谢") == nil)
        #expect(Self.offer("我明天发给你", after: "  \n谢谢") != nil)
        #expect(Self.offer("你好\n我明天发给你") != nil)
        #expect(Self.offer("我明天发给你\n你好") == nil)
        #expect(Self.offer("我明天发给你。你好") == nil)
        #expect(Self.offer("") == nil && Self.offer("。") == nil && Self.offer("我") == nil)
    }

    @Test func aTimeGoneByIsNothing() {
        let evening = Self.date(22, 20)
        #expect(Self.offer("我今天下午3点发给你", at: evening) == nil)
        #expect(Self.offer("I'll send it today at 3pm", at: evening) == nil)
        #expect(Self.offer("我12月23日发给你", at: evening)?.draft.due?.day == 23)
    }

    @Test func theTitleIsAtMostFortyCharacters() {
        let long = String(repeating: "很长的报价单和合同", count: 8)
        let offer = Self.offer("我明天下午3点把\(long)发给你")
        #expect(offer?.title.count == 40 && offer?.title.hasPrefix("把很长的报价单") == true && offer?.title == offer?.draft.title)
    }

    @Test func closingPunctuationIsKnown() {
        for text in ["。", "你。", "!", "！", "."] { #expect(PromiseReminder.closes(text), "\(text)") }
        for text in ["", "，", "？", "?", "你", " "] { #expect(!PromiseReminder.closes(text), "\(text)") }
    }
}
