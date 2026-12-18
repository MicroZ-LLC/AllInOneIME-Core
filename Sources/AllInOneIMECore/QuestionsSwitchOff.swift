import Foundation

/// "Remember recent questions" being turned off on this Mac, in this process, by questions file
/// (`ICloudSyncEngine.forgetQuestionsSeen`). From the moment that call returns, every commit of a sync run refuses
/// (`ICloudSyncEngine.commitQuestions`), whatever the run did with the forgotten mark (read it, deleted it), until the
/// switch-off is over:
/// - complete: this Mac's file holds no question (missing, or none in it) and the config says "Remember" off, both read
///   at one moment under `QuestionHistory.fileLock` by a commit or by a run that doesn't sync the questions
///   (`ICloudSyncEngine.switchOffHolds`);
/// - or turned on again: a question written into the file after it was cleared (`written`). A question is recorded
///   only with "Remember" on, and one recorded after the switch goes off is queued behind its clear
///   (`QuestionHistory.fileQueue`), after its save.
///
/// Until then a commit refuses whatever the file holds: also a merge of iCloud's questions into a file already
/// cleared, the config not saved yet, which would leave them here once "Remember" is saved off. A commit past its
/// checks when the switch-off comes completes (it is ordered before it): turning "Remember" off never waits for a
/// commit's file I/O. In memory, behind a lock never held across I/O: the shell turns "Remember" off on the main thread.
/// A relaunch starts without it: a switch-off whose save never happened is then "Remember" on, as Settings shows it.
enum QuestionsSwitchOff {
    /// How far it got: begun (the file not written since), or the file cleared (written with no question).
    enum Stage { case begun, cleared }

    private static let stages = Locked<[String: Stage]>(initialState: [:])

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    /// "Remember" being turned off (again) for the questions file at `url`: every commit refuses from now.
    static func begin(_ url: URL) {
        stages.withLock { $0[key(url)] = .begun }
    }

    /// Whether one is going on for the file at `url`.
    static func isOn(_ url: URL) -> Bool {
        stages.withLock { $0[key(url)] != nil }
    }

    /// The file at `url` written (`QuestionHistory.writeHeld`, under `QuestionHistory.fileLock`), with a question in it or
    /// none. None: the questions it had are gone (the switch-off's clear). One after that: asked with "Remember" on
    /// again, so the switch-off is over. One before the clear (asked just before the switch, or the merge of a commit
    /// past its checks) changes nothing.
    static func written(_ url: URL, questions: Bool) {
        stages.withLock { stages in
            let key = key(url)
            switch (stages[key], questions) {
            case (.begun?, false): stages[key] = .cleared
            case (.cleared?, true): stages[key] = nil
            default: break
            }
        }
    }

    /// Whether one holds for the file at `url`, `complete` as read now under `QuestionHistory.fileLock` (no question in
    /// the file, "Remember" off in the config): ended then.
    static func holds(_ url: URL, complete: Bool) -> Bool {
        stages.withLock { stages in
            let key = key(url)
            guard stages[key] != nil else { return false }
            if complete { stages[key] = nil }
            return !complete
        }
    }
}
