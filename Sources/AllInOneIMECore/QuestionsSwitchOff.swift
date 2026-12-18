import Foundation

/// "Remember recent questions" being turned off on this Mac, in this process, by questions file
/// (`ICloudSyncEngine.forgetQuestionsSeen`). From the moment that call returns, every commit of a sync run refuses
/// (`ICloudSyncEngine.commitQuestions`), whatever the run did with the forgotten mark (read it, deleted it), until the
/// switch-off is over:
/// - done: its own clear (the file written with no question, `written`) and the switch saved off (the config file
///   written with "Remember" off, `configSaved`), both after it began, in either order. Turned on again after that, the
///   questions sync at the next run, no question asked;
/// - complete: this Mac's file holds no question (missing, or none in it) and the config says "Remember" off, both read
///   at one moment under `QuestionHistory.fileLock` by a commit or by a run that doesn't sync the questions
///   (`ICloudSyncEngine.switchOffHolds`);
/// - or turned on again: a question written into the file after it was cleared (`written`). A question is recorded
///   only with "Remember" on, and one recorded after the switch goes off is queued behind its clear
///   (`QuestionHistory.fileQueue`), after its save.
///
/// A write queued on the questions' file queue before the switch-off began (a Clear, a question's save, an earlier
/// switch-off's clear) is neither its clear nor a question asked after it: each switch-off begins a generation, a write
/// queued (`QuestionHistory.updateLater`) belongs to the one it was queued in, and only those of the switch-off's own
/// generation or later count. A write made at once (`QuestionHistory.write`, `update`, a sync's merge) is of the latest.
///
/// Until then a commit refuses whatever the file holds: also a merge of iCloud's questions into a file already
/// cleared, the config not saved yet, which would leave them here once "Remember" is saved off. A commit past its
/// checks when the switch-off comes completes (it is ordered before it): turning "Remember" off never waits for a
/// commit's file I/O. In memory, behind a lock never held across I/O: the shell turns "Remember" off on the main thread.
/// A relaunch starts without it: a switch-off whose save never happened is then "Remember" on, as Settings shows it.
enum QuestionsSwitchOff {
    /// One going on: the generation it began, the config file its switch is saved in, and how far it got.
    private struct Off {
        let generation: Int
        let config: String
        /// Its clear done: the file written with no question by a write of its generation or a later one.
        var cleared = false
        /// The config saved with "Remember" off since it began.
        var saved = false
    }

    /// The latest generation (each switch-off begins one) and the switch-offs going on, by questions file.
    private static let state = Locked<(generation: Int, offs: [String: Off])>(initialState: (0, [:]))

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    /// "Remember" being turned off (again) for the questions file at `url`, its switch saved in the config file at
    /// `config`: every commit refuses from now. A new generation: what was queued before it is older.
    static func begin(_ url: URL, config: URL) {
        state.withLock { state in
            state.generation += 1
            state.offs[key(url)] = Off(generation: state.generation, config: key(config))
        }
    }

    /// The generation a write queued now belongs to (`QuestionHistory.updateLater`).
    static var generation: Int { state.withLock { $0.generation } }

    /// Whether one is going on for the file at `url`.
    static func isOn(_ url: URL) -> Bool {
        state.withLock { $0.offs[key(url)] != nil }
    }

    /// The file at `url` written (`QuestionHistory.writeHeld`, under `QuestionHistory.fileLock`), with a question in it or
    /// none, by a write queued in generation `queued` (nil: made at once, the latest). One queued before the switch-off
    /// began changes nothing. None: the questions it had are gone (the switch-off's clear: over if the switch is saved
    /// off too). One after that: asked with "Remember" on again, so the switch-off is over. One before the clear (asked
    /// just before the switch, or the merge of a commit past its checks) changes nothing.
    static func written(_ url: URL, questions: Bool, queued: Int? = nil) {
        state.withLock { state in
            let key = key(url)
            guard var off = state.offs[key], queued.map({ $0 >= off.generation }) ?? true else { return }
            if questions {
                if off.cleared { state.offs[key] = nil }
            } else {
                off.cleared = true
                state.offs[key] = off.saved ? nil : off
            }
        }
    }

    /// The config file at `url` written with "Remember" on or off (`AIConfig.writing`, `Config.write`), once written. Off:
    /// the switch of every switch-off saved there is saved (over if its clear is done too). Takes no other lock: called
    /// with `AIConfig.fileLock` held.
    static func configSaved(_ url: URL, remember: Bool) {
        guard !remember else { return }
        state.withLock { state in
            let config = key(url)
            for (file, var off) in state.offs where off.config == config {
                off.saved = true
                state.offs[file] = off.cleared ? nil : off
            }
        }
    }

    /// Whether one holds for the file at `url`, `complete` as read now under `QuestionHistory.fileLock` (no question in
    /// the file, "Remember" off in the config): ended then.
    static func holds(_ url: URL, complete: Bool) -> Bool {
        state.withLock { state in
            let key = key(url)
            guard state.offs[key] != nil else { return false }
            if complete { state.offs[key] = nil }
            return !complete
        }
    }
}
