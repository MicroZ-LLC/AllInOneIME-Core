import Foundation
import Testing
@testable import AllInOneIMECore

struct PromiseReminder079OfferAcceptanceTests {
    typealias Promise = PromiseReminder079.Promise

    static let simplified: [Promise] = [
        Promise("我明天下午3点发给你", "发给你", "2026-12-23 15:00"),
        Promise("我明天下午三点发给你", "发给你", "2026-12-23 15:00"),
        Promise("我明天下午3点把报价发给你", "把报价发给你", "2026-12-23 15:00"),
        Promise("明天下午3点我发给你", "发给你", "2026-12-23 15:00"),
        Promise("我明天上午10点给你回电话", "给你回电话", "2026-12-23 10:00"),
        Promise("我明天早上9点交报告", "交报告", "2026-12-23 09:00"),
        Promise("我明天下午把合同改好", "把合同改好", "2026-12-23 15:00"),
        Promise("我明天晚上回复你", "回复你", "2026-12-23 20:00"),
        Promise("我明天发给你", "发给你", "2026-12-23"),
        Promise("我后天发给你", "发给你", "2026-12-24"),
        Promise("我后天下午带样品过去", "带样品过去", "2026-12-24 15:00"),
        Promise("我今天下午5点前提交代码", "提交代码", "2026-12-22 17:00"),
        Promise("我下午3点打给你", "打给你", "2026-12-22 15:00"),
        Promise("我今晚把照片传给你", "把照片传给你", "2026-12-22 20:00"),
        Promise("我晚上8点给妈妈打电话", "给妈妈打电话", "2026-12-22 20:00"),
        Promise("我周五交方案", "交方案", "2026-12-25"),
        Promise("我周五下午和你对一下数据", "和你对一下数据", "2026-12-25 15:00"),
        Promise("我下周三回复你", "回复你", "2026-12-30"),
        Promise("我下周一把发票寄出去", "把发票寄出去", "2026-12-28"),
        Promise("我周末整理好文档", "整理好文档", "2026-12-26"),
        Promise("我1月5号付款", "付款", "2027-01-05"),
        Promise("我明天下午3点发给你。", "发给你", "2026-12-23 15:00"),
        Promise("我明天下午3点发给你！", "发给你", "2026-12-23 15:00"),
        Promise("我明天下午3点之前发给你", "发给你", "2026-12-23 15:00"),
        Promise("我来明天订会议室", "订会议室", "2026-12-23", or: ["来订会议室"]),
        Promise("我会在周五前改好", "改好", "2026-12-25", or: ["会改好", "会在改好", "在改好"]),
        Promise("我会明天发给你", "发给你", "2026-12-23", or: ["会发给你"]),
        Promise("我去明天取文件", "取文件", "2026-12-23", or: ["去取文件"]),
        Promise("我明天再发给你", "发给你", "2026-12-23", or: ["再发给你"]),
        Promise("我稍后，明天上午10点，发给你", "发给你", "2026-12-23 10:00", or: ["稍后，发给你", "稍后发给你"]),
        Promise("好的，我明天发给你", "发给你", "2026-12-23", or: ["好的，发给你"]),
    ]

    static let traditional: [Promise] = [
        Promise("我明天下午3點發給你", "發給你", "2026-12-23 15:00"),
        Promise("我明天下午3點把報價發給你", "把報價發給你", "2026-12-23 15:00"),
        Promise("我明天上午10點給你回電話", "給你回電話", "2026-12-23 10:00"),
        Promise("我明天下午把合約改好", "把合約改好", "2026-12-23 15:00"),
        Promise("我明天早上交報告", "交報告", "2026-12-23 09:00"),
        Promise("我後天傳給你", "傳給你", "2026-12-24"),
        Promise("我下午3點打給你", "打給你", "2026-12-22 15:00"),
        Promise("我今晚回覆你", "回覆你", "2026-12-22 20:00"),
        Promise("我週五交企劃書", "交企劃書", "2026-12-25"),
        Promise("我下週三回覆你", "回覆你", "2026-12-30"),
        Promise("我下週一寄出發票", "寄出發票", "2026-12-28"),
        Promise("我週末整理好檔案", "整理好檔案", "2026-12-26"),
        Promise("我會在週五前改好", "改好", "2026-12-25", or: ["會改好", "會在改好", "在改好"]),
        Promise("我來明天訂會議室", "訂會議室", "2026-12-23", or: ["來訂會議室"]),
    ]

    static let english: [Promise] = [
        Promise("I'll send you the quote tomorrow at 3pm", "send you the quote", "2026-12-23 15:00"),
        Promise("I will send the report tomorrow", "send the report", "2026-12-23"),
        Promise("I’ll send the report tomorrow", "send the report", "2026-12-23"),
        Promise("I'll call you tomorrow morning", "call you", "2026-12-23 09:00"),
        Promise("Tomorrow at 10am I'll review the draft", "review the draft", "2026-12-23 10:00"),
        Promise("I'll get back to you on Friday", "get back to you", "2026-12-25"),
        Promise("I will reply to Sam tonight", "reply to Sam", "2026-12-22 20:00"),
        Promise("I'll share the notes this afternoon", "share the notes", "2026-12-22 15:00"),
        Promise("I'll push the fix at 5pm", "push the fix", "2026-12-22 17:00"),
        Promise("I'll book the room on Monday", "book the room", "2026-12-28"),
        Promise("I will finish the slides next week", "finish the slides", "2026-12-28"),
        Promise("I'll pay the invoice next Tuesday.", "pay the invoice", "2026-12-29"),
        Promise("I'm going to email the client tomorrow", "email the client", "2026-12-23",
                or: ["going to email the client"]),
        Promise("Let me send you the file tonight", "send you the file", "2026-12-22 20:00",
                or: ["Let me send you the file"]),
        Promise("Will do, I'll update the sheet tomorrow", "update the sheet", "2026-12-23",
                or: ["Will do, update the sheet"]),
    ]

    @Test(arguments: simplified)
    func aPromiseInSimplifiedChineseIsOffered(_ promise: Promise) {
        PromiseReminder079.expect(promise)
    }

    @Test(arguments: traditional)
    func aPromiseInTraditionalChineseIsOffered(_ promise: Promise) {
        PromiseReminder079.expect(promise)
    }

    @Test(arguments: english)
    func aPromiseInEnglishIsOffered(_ promise: Promise) {
        PromiseReminder079.expect(promise)
    }

    @Test func onlyTheCaretsLineIsRead() {
        #expect(PromiseReminder079.offer("你发给我吗？\n我明天发给你")?.title == "发给你")
        #expect(PromiseReminder079.offer("Did you see it?\nI'll reply tomorrow")?.title == "reply")
        PromiseReminder079.nothing("我明天发给你\n")
        PromiseReminder079.nothing("我明天发给你\n好的")
    }

    @Test func onlyAtTheEndOfTheLine() {
        PromiseReminder079.nothing("我明天发给你", after: "一份报价")
        PromiseReminder079.nothing("I'll send it tomorrow", after: " if I can")
        #expect(PromiseReminder079.offer("我明天发给你", after: "\n另外一件事") != nil)
    }

    @Test(arguments: [
        "我明天把上周讨论过的那份关于明年市场推广计划和预算安排的详细报告连同所有附件一起整理好发给你和团队里的每一个人",
        "I'll send you the complete revised budget proposal with all the appendices and supporting figures tomorrow",
    ])
    func theTitleIsAtMostFortyCharacters(_ text: String) throws {
        let offer = try #require(PromiseReminder079.offer(text))
        #expect(offer.title.count <= 40 && !offer.title.isEmpty)
        #expect(offer.draft.title.count <= 40)
    }
}
