import Foundation

enum ReminderSource: Equatable {
    case command(input: String)
    case promise

    static let promiseNoticeLasts: TimeInterval = 2

    var name: String { self == .promise ? "a promise's reminder" : "@reminder" }

    func added(_ reminder: ReminderDraft) -> String {
        guard self != .promise else { return PromiseReminder.added(reminder) }
        let when = reminder.due == nil ? "" : tr("：", ": ") + UIText.when(reminder)
        return tr("已加到提醒事项", "Added to Reminders") + when
    }

    func failed(_ reason: String, needsTheUser: Bool) -> SaveOutcome.Result {
        switch self {
        case let .command(input): return .failed(reason: reason, command: .reminder, text: input, needsTheUser: needsTheUser)
        case .promise: return .promiseNotAdded(reason: reason)
        }
    }
}

extension SessionTasks {
    func addReminder(
        _ reminder: ReminderDraft, from source: ReminderSource, progress: String, fieldSession: Int,
        with services: SessionServices, errorKind: @escaping @Sendable (Error) -> String
    ) {
        let (add, remark, needsTheUser) = (services.addReminder, services.reminderRemark, services.needsTheUser)
        start(nil) { post in
            let result: SaveOutcome.Result
            var remarked: String?
            do {
                try await add(reminder)
                Self.log.notice("\(source.name): added")
                remarked = remark(reminder)
                result = .saved(source.added(reminder) + (remarked.map { tr("。", ". ") + $0 } ?? ""))
            } catch {
                Self.log.error("\(source.name): not added: \(errorKind(error))")
                result = source.failed(UIText.describe(error), needsTheUser: needsTheUser(error))
            }
            post(
                .saved(
                    SaveOutcome(
                        result: result, progress: progress, fieldSession: fieldSession,
                        noticeLasts: source == .promise && remarked == nil ? ReminderSource.promiseNoticeLasts : nil)))
        }
    }
}
