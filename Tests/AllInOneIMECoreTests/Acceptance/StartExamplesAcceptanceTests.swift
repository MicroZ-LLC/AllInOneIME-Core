import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct StartExamplesAcceptanceTests {
    typealias Suite = StartExamplesAcceptanceTests

    static let sum = "200*15%"
    static let time = "明天下午三点开会"
    static let app = "safari"
    static let timePinyin = "mingtianxiawusandiankaihui"

    static let triggers = ["@", "~"]

    static let safari = SearchResult(name: "Safari", path: "/Applications/Safari.app")
    static let apps = [SearchResult(name: "Slack", path: "/Applications/Slack.app"),
                       SearchResult(name: "System Settings", path: "/System/Applications/System Settings.app", chineseName: "系统设置"),
                       safari,
                       SearchResult(name: "Calendar", path: "/System/Applications/Calendar.app", chineseName: "日历")]

    final class Model: AppleModelBackend, @unchecked Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["en", "zh"]
        private let asked = Locked<[AppleModelRequest]>(initialState: [])

        var requests: [AppleModelRequest] { asked.withLock { $0 } }

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            asked.withLock { $0.append(request) }
            return AsyncThrowingStream { continuation in
                continuation.yield(AppleModelSnapshot(text: "OK"))
                continuation.finish()
            }
        }
    }

    static func found(_ query: String) -> [SearchResult] {
        let keywords = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !keywords.isEmpty else { return [] }
        return apps.filter { app in
            let words = ([app.name] + (app.chineseName.map { [$0] } ?? [])).flatMap { $0.lowercased().split(separator: " ").map(String.init) }
            return keywords.allSatisfy { keyword in words.contains { $0.hasPrefix(keyword) } }
        }
    }

    static func tomorrowAtThree(_ calendar: Calendar, _ now: Date) -> Date? {
        calendar.date(byAdding: .day, value: 1, to: now).flatMap { calendar.date(bySettingHour: 15, minute: 0, second: 0, of: $0) }
    }

    static func reminder(in text: String) -> ReminderDraft {
        let (calendar, now) = (ReminderParser.localCalendar, Date())
        let parser = ReminderParser(calendar: calendar) { written in
            guard let range = written.range(of: "明天下午三点") ?? written.range(of: "明天下午3点"),
                  let date = tomorrowAtThree(calendar, now) else { return [] }
            return [ReminderParser.Match(range: range, date: date)]
        }
        return parser.parse(text, now: now)
    }

    final class Field {
        let host: FakeHost
        let model = Model()
        let trigger: String
        let reminders = Locked<[ReminderDraft]>(initialState: [])

        init(trigger: String, english: Bool) {
            var config = Config.default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
            config.provider = .apple
            config.claudeInBackground = false
            config.commandTrigger = trigger
            let (fixed, engine, added) = (config, FakeEngine(), reminders)
            engine.dictionary[Suite.timePinyin] = [Suite.time]
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model),
                                           loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            services.instantResults = { query, _ in Suite.found(query) }
            services.searchFiles = { _, _ in [] }
            services.loadCommandUsage = { CommandUsage() }
            services.saveCommandUsage = { _ in }
            services.parseReminder = { Suite.reminder(in: $0) }
            services.addReminder = { draft in added.withLock { $0.append(draft) } }
            self.trigger = trigger
            host = FakeHost(services: services)
            host.focus()
            if english { host.composer.setInputMode(.english) }
        }

        var rows: [PanelModel.Row] {
            let candidates = Set(host.composer.engineState.isComposing ? host.composer.engineState.candidates.map(\.text) : [])
            return (host.panel?.rows ?? []).filter { !candidates.contains($0.text) }
        }
        var first: String { rows.first.map { $0.text + " " + $0.comment } ?? "" }
        var texts: [String] { rows.map { $0.comment.isEmpty ? $0.text : "\($0.text) | \($0.comment)" } }
        var firstIsHighlighted: Bool {
            guard let panel = host.panel, let index = panel.highlighted, panel.rows.indices.contains(index) else { return false }
            return panel.rows[index] == rows.first
        }

        func typeAfterTheKey(_ text: String) { host.type(trigger + text) }
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let fields: [(trigger: String, english: Bool)] = triggers.flatMap { trigger in [false, true].map { (trigger, $0) } }

    @Test func theSumGivesItsValueFirst() async {
        await inEnglish {
            for (trigger, english) in Suite.fields {
                let field = Field(trigger: trigger, english: english)
                field.typeAfterTheKey(Suite.sum)
                let row = field.rows.first?.text.trimmingCharacters(in: .whitespaces) ?? ""
                #expect(row.hasPrefix("=") && row.contains("30"), "\(trigger), English \(english): \(field.texts)")
                #expect(field.firstIsHighlighted, "\(trigger), English \(english): \(field.texts)")
                #expect(field.model.requests.isEmpty, "sent before ⏎")
                field.host.press(FakeHost.enter)
                #expect(field.host.document == "30" && field.host.marked.isEmpty,
                        "\(trigger), English \(english): \(field.host.document)|\(field.host.marked)")
                #expect(!field.host.settle(timeout: 0.3) { !field.model.requests.isEmpty }, "a value was sent to the AI")
                #expect(field.host.opened.isEmpty && field.reminders.withLock { $0 }.isEmpty)
            }
        }
    }

    func expectReminderFirst(_ field: Field, _ how: String) {
        let expected = Suite.reminder(in: Suite.time)
        #expect(expected.title == "开会" && expected.hasTime, "the stand-in reads \(expected)")
        #expect(field.first.contains(field.trigger + Command.reminder.name) && field.first.contains("开会"),
                "\(field.trigger), \(how): \(field.texts)")
        #expect(field.first.contains(UIText.when(expected)), "\(field.trigger), \(how): \(UIText.when(expected)): \(field.texts)")
        #expect(field.firstIsHighlighted, "\(field.trigger), \(how): \(field.texts)")
        #expect(field.model.requests.isEmpty && field.reminders.withLock { $0 }.isEmpty, "\(how): sent or added before ⏎")
    }

    @Test func theTimeGivesAReminderFirst() async {
        await inEnglish {
            for trigger in Suite.triggers {
                let field = Field(trigger: trigger, english: false)
                field.typeAfterTheKey(Suite.timePinyin)
                field.host.press(FakeHost.space)
                expectReminderFirst(field, "pinyin and Space")
                field.host.press(FakeHost.enter)
                let expected = Suite.reminder(in: Suite.time)
                #expect(field.host.settle(timeout: 5) { !field.reminders.withLock { $0 }.isEmpty }, "\(trigger): no reminder added")
                let added = field.reminders.withLock { $0 }
                #expect(added == [expected], "\(trigger): \(added)")
                let calendar = ReminderParser.localCalendar
                let due = Suite.tomorrowAtThree(calendar, Date()).map { calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0) }
                #expect(added.first?.due?.day == due?.day && added.first?.due?.hour == 15 && added.first?.due?.minute == 0,
                        "\(trigger): due \(String(describing: added.first?.due))")
                #expect(!field.host.settle(timeout: 0.3) { !field.model.requests.isEmpty }, "a reminder was sent to the AI")
                #expect(field.host.opened.isEmpty)
            }
        }
    }

    @Test func theTimeGivesAReminderFirstWhileItsPinyinIsComposed() async {
        await inEnglish {
            for trigger in Suite.triggers {
                let field = Field(trigger: trigger, english: false)
                field.typeAfterTheKey(Suite.timePinyin)
                expectReminderFirst(field, "pinyin composed")
            }
        }
    }

    @Test func theTimeGivesAReminderFirstAsItsCharacters() async {
        await inEnglish {
            for (trigger, english) in Suite.fields {
                let field = Field(trigger: trigger, english: english)
                field.typeAfterTheKey(Suite.time)
                expectReminderFirst(field, "characters, English \(english)")
                field.host.press(FakeHost.enter)
                #expect(field.host.settle(timeout: 5) { !field.reminders.withLock { $0 }.isEmpty }, "\(trigger): no reminder added")
                #expect(field.reminders.withLock { $0 } == [Suite.reminder(in: Suite.time)])
                #expect(field.model.requests.isEmpty)
            }
        }
    }

    @Test func theAppGivesSafariFirst() async {
        await inEnglish {
            for (trigger, english) in Suite.fields {
                let field = Field(trigger: trigger, english: english)
                field.typeAfterTheKey(Suite.app)
                #expect(field.rows.first?.text.contains("Safari") == true, "\(trigger), English \(english): \(field.texts)")
                #expect(field.firstIsHighlighted, "\(trigger), English \(english): \(field.texts)")
                #expect(field.model.requests.isEmpty && field.host.opened.isEmpty, "sent or opened before ⏎")
                field.host.press(FakeHost.enter)
                field.host.settle(timeout: 5) { !field.host.opened.isEmpty }
                #expect(field.host.opened == [Suite.safari.path], "\(trigger), English \(english): \(field.host.opened)")
                #expect(!field.host.settle(timeout: 0.3) { !field.model.requests.isEmpty }, "an app was sent to the AI")
                #expect(field.reminders.withLock { $0 }.isEmpty)
            }
        }
    }
}
