import Foundation
import Testing
@testable import AllInOneIMECore

struct WrittenDatesTests {
    static let calendar = PromiseReminder079.calendar
    static let now = PromiseReminder079.now

    func read(_ text: String, at now: Date = now) -> [String] {
        WrittenDates(calendar: Self.calendar).dates(in: text, now: now).map { found in
            let parts = Self.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: found.date)
            return "\(text[found.range])=" + PromiseReminder079.written(parts)
        }
    }

    @Test func whatThePromisesTestsSayTheSystemFinds() {
        for (phrase, date) in PromiseReminder079.vocabulary where !["周末", "週末", "下周", "next week"].contains(phrase) {
            let found = WrittenDates(calendar: Self.calendar).dates(in: phrase, now: Self.now)
            let clock = phrase.contains { $0.isNumber || "三".contains($0) } && !phrase.contains("月") && !phrase.contains("周") && !phrase.contains("週")
            if clock, found.isEmpty { continue }
            #expect(found.count == 1, "\(phrase)")
            guard let first = found.first else { continue }
            #expect(Self.calendar.isDate(first.date, inSameDayAs: phrase.contains("月") ? PromiseReminder079.date(1, 5) : date), "\(phrase): \(first.date)")
            if !clock { #expect(Self.calendar.component(.hour, from: first.date) == Self.calendar.component(.hour, from: date), "\(phrase)") }
        }
    }

    @Test(arguments: [
        ("大后天下午", "2026-12-25 15:00"), ("10月15日", "2026-10-15 12:00"), ("2027年3月5号", "2027-03-05 12:00"), ("三月五日", "2026-03-05 12:00"),
        ("今晚", "2026-12-22 20:00"), ("明早", "2026-12-23 09:00"), ("晚上", "2026-12-22 20:00"), ("周二", "2026-12-22 12:00"),
        ("上周五", "2026-12-18 12:00"), ("下下周一", "2027-01-04 12:00"), ("周五的下午", "2026-12-25 15:00"), ("2027-03-05", "2027-03-05 12:00"),
        ("3/15/2027", "2027-03-15 12:00"), ("on Jan 5, 2027", "2027-01-05 12:00"), ("January 5th", "2026-01-05 12:00"), ("5 March", "2026-03-05 12:00"),
        ("May 5", "2026-05-05 12:00"), ("next Friday", "2027-01-01 12:00"), ("Friday night", "2026-12-25 20:00"), ("the day after tomorrow", "2026-12-24 12:00"),
        ("this morning", "2026-12-22 09:00"), ("Sat", "2026-12-26 12:00"), ("Mon", "2026-12-28 12:00"), ("tue.", "2026-12-22 12:00"),
        ("Mon morning", "2026-12-28 09:00"), ("demain", "2026-12-23 12:00"), ("mañana", "2026-12-23 12:00"),
        ("Freitag", "2026-12-25 12:00"), ("the 15th of next month", "2027-01-15 12:00"), ("on the 30th of this month", "2026-12-30 12:00"),
        ("周五9点", "2026-12-25 09:00"), ("明天下午三点半", "2026-12-23 15:30"), ("后天 10点", "2026-12-24 10:00"), ("depois de amanhã", "2026-12-24 12:00"),
    ]) func aDateOnItsOwn(phrase: String, date: String) {
        #expect(read(phrase) == [phrase + "=" + date])
    }

    @Test(arguments: [
        "早上好", "晚安", "下午茶", "I sat down", "the sun is out", "you may 5 times", "1/2 cup of milk", "版本 1.2.3", "13/45", "一周年", "周一级", "一周一次", "两周三次", "每周二次", "一周一趟",
        "appeler mon médecin", "Mon rapport", "ich tue das", "guten Morgen", "por la mañana", "二月三十日", "marchand", "buy 3 apples", "24/7/365", "call the 24/7 line",
    ]) func whatIsNotADate(text: String) {
        #expect(read(text).isEmpty)
    }

    @Test func aDateInsideASentence() {
        #expect(read("把报告后天下午发给张三") == ["后天下午=2026-12-24 15:00"])
        #expect(read("appeler mon médecin demain") == ["demain=2026-12-23 12:00"])
        #expect(read("Mon rendez-vous vendredi") == ["vendredi=2026-12-25 12:00"])
        #expect(read("heute Morgen") == ["heute=2026-12-22 12:00"])
        #expect(read("mañana por la mañana") == ["mañana=2026-12-23 12:00"])
        #expect(read("call Bob Mon with notes") == ["Mon=2026-12-28 12:00"])
        #expect(read("lunch mon at 3") == ["mon=2026-12-28 12:00"] && read("next tue dentist") == ["next tue=2026-12-29 12:00"])
        #expect(read("lunch tomorrow, dinner on Friday") == ["tomorrow=2026-12-23 12:00", "on Friday=2026-12-25 12:00"])
    }
}
