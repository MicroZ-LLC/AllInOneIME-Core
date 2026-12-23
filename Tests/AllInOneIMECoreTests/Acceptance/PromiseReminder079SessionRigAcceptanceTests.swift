import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum PromiseReminder079Session {
    typealias Settings = AutocompleteTests.Settings

    static let promise = "I'll send you the quote tomorrow at 3pm."
    static let unfinished = "I'll send you the quote tomorrow at 3pm"

    final class Reminders: @unchecked Sendable {
        private let lock = NSLock()
        private var drafts: [ReminderDraft] = []
        var refuses = false
        var added: [ReminderDraft] { lock.withLock { drafts } }

        func add(_ draft: ReminderDraft) throws {
            lock.withLock { drafts.append(draft) }
            if refuses { throw SessionServicesError.unsupported }
        }
    }

    struct Rig {
        let autocomplete: AutocompleteTests.Rig
        let reminders: Reminders
        var host: FakeHost { autocomplete.host }
        var model: ContinuingModel { autocomplete.model }
        var clock: Uptime { autocomplete.clock }

        func rest() {
            clock.advance(0.7)
            for _ in 0..<2 {
                host.fireTimers()
                host.settle(timeout: 0.1) { false }
            }
            host.settle(timeout: 20) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
        }

        func freshField() {
            host.document = ""
            host.focus()
        }

        func offered(_ text: String) {
            host.type(text)
            rest()
            clock.advance(0.5)
        }

        func takes(sourceLocation: SourceLocation = #_sourceLocation) {
            let before = reminders.added.count
            let document = host.document
            #expect(host.press(FakeHost.tab), "Tab takes the offer", sourceLocation: sourceLocation)
            host.settle(timeout: 5) { reminders.added.count > before }
            #expect(reminders.added.count == before + 1, sourceLocation: sourceLocation)
            #expect(host.document == document, "Tab never changes the text", sourceLocation: sourceLocation)
        }

        func tabIsTheApps(_ why: Comment = "", sourceLocation: SourceLocation = #_sourceLocation) {
            let before = reminders.added.count
            #expect(!host.press(FakeHost.tab), why, sourceLocation: sourceLocation)
            host.settle(timeout: 0.2) { false }
            #expect(reminders.added.count == before, why, sourceLocation: sourceLocation)
        }
    }

    static func parse(_ text: String) -> ReminderDraft {
        let calendar = ReminderParser.localCalendar
        let today = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let afternoon = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: tomorrow)!
        let found = ["tomorrow at 3pm": afternoon, "明天下午3点": afternoon, "tomorrow": tomorrow, "明天": tomorrow]
        return ReminderParser(calendar: calendar) { PromiseReminder079.matches(in: $0, from: found) }
            .parse(text, now: Date())
    }

    static func rig(_ settings: Settings = Settings(), app: String = "com.example.editor",
                    store: AutocompleteStore = AutocompleteStore(), reminders: Reminders = Reminders(),
                    _ adjust: (inout SessionServices) -> Void = { _ in }) -> Rig {
        let rig = AutocompleteTests().rig(settings, app: app, model: ContinuingModel(), store: store) { services in
            services.parseReminder = { parse($0) }
            services.addReminder = { try reminders.add($0) }
            adjust(&services)
        }
        return Rig(autocomplete: rig, reminders: reminders)
    }
}
