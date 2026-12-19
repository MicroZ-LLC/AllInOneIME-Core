import Foundation

/// "Remember recent questions" being turned off on this Mac, in this process, by questions file
/// (`ICloudSyncEngine.forgetQuestionsSeen`). From the moment that call returns, every commit of a sync run refuses
/// (`ICloudSyncEngine.commitQuestions`), whatever the run did with the forgotten mark (read it, deleted it), until the
/// switch-off is over:
/// - done: its own clear (the file written with no question, `written`) and the switch saved off (the config file
///   written with "Remember" off, `configSaved`), or its save failed (Settings back to "Remember" on, `saveFailed`),
///   both after it began, in either order. Turned on again after that, the questions sync at the next run, no question
///   asked;
/// - complete: this Mac's file holds no question (missing, or none in it) and the config says "Remember" off, both read
///   at one moment under `QuestionHistory.fileLock` by a commit or by a run that doesn't sync the questions
///   (`ICloudSyncEngine.switchOffHolds`), and every write queued for the file has run: one queued before it began (an
///   older Clear leaves the file without a question, but a question's save queued after that Clear would put one back),
///   and one after (its own clear, still to come: an empty file read before it is not its end);
/// - or turned on again: a question written into the file after it was cleared (`written`). A question is recorded
///   only with "Remember" on, and one recorded after the switch goes off is queued behind its clear
///   (`QuestionHistory.fileQueue`), after its save.
///
/// A write queued on the questions' file queue before the switch-off began (a Clear, a question's save, an earlier
/// switch-off's clear) is neither its clear nor a question asked after it: each write queued
/// (`QuestionHistory.updateLater`, `clearLater`) takes a ticket, a switch-off keeps the last one given before it began,
/// and only writes with a later one count. A write made at once (`QuestionHistory.write`, `update`) is the latest; a
/// sync's merge is older than every switch-off (`mergeTicket`: its empty write, a remote Clear applied by a commit past
/// its checks, is not the switch-off's own clear). A question's save queued before a switch-off began and not run until
/// after its clear is dropped when it runs (`forgotten`), though the switch-off be over: the user turned "Remember" off
/// after asking it. One that runs before the clear is cleared with the rest.
///
/// Until then a commit refuses whatever the file holds: also a merge of iCloud's questions into a file already
/// cleared, the config not saved yet, which would leave them here once "Remember" is saved off. A commit past its
/// checks when the switch-off comes completes (it is ordered before it): turning "Remember" off never waits for a
/// commit's file I/O. In memory, behind a lock never held across I/O: the shell turns "Remember" off on the main thread.
/// A relaunch starts without it: a switch-off whose save never happened is then "Remember" on, as Settings shows it.
enum QuestionsSwitchOff {
    /// One going on: the last write queued before it began, the config file its switch is saved in, and how far it got.
    private struct Off {
        /// The ticket of the last write queued before it began (`queue`): the writes up to it are older.
        let older: Int
        let config: String
        /// Its clear done: the file written with no question by a write queued after it began, or made at once.
        var cleared = false
        /// The config saved with "Remember" off since it began.
        var saved = false
    }

    /// The last ticket given to a write queued (`queue`), the questions file of each write queued that hasn't run yet,
    /// by ticket, and the switch-offs going on, by questions file.
    private struct State {
        var queued = 0
        var pending: [Int: String] = [:]
        var offs: [String: Off] = [:]
        /// The last switch-off's `older` per file, kept after it is over, and whether its clear has run (`forgotten`).
        var floors: [String: (older: Int, cleared: Bool)] = [:]
    }

    private static let state = Locked<State>(initialState: State())

    /// The ticket of a write that is no write queued after any switch-off began: a sync's merge (`QuestionHistory.writeHeld`).
    static let mergeTicket = 0

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    /// "Remember" being turned off (again) for the questions file at `url`, its switch saved in the config file at
    /// `config`: every commit refuses from now. What was queued before it is older, and forgotten when it runs, even after
    /// this switch-off is over.
    static func begin(_ url: URL, config: URL) {
        state.withLock { state in
            state.floors[key(url)] = (state.queued, false)
            state.offs[key(url)] = Off(older: state.queued, config: key(config))
        }
    }

    /// A write to the file at `url` queued now (`QuestionHistory.updateLater`, on the caller's thread): its ticket, the
    /// write pending until it has run (`ran`).
    static func queue(_ url: URL) -> Int {
        state.withLock { state in
            state.queued += 1
            state.pending[state.queued] = key(url)
            return state.queued
        }
    }

    /// The write queued with `ticket` has run, whether it wrote or failed (`QuestionHistory.update`, under
    /// `QuestionHistory.fileLock`).
    static func ran(_ ticket: Int) {
        state.withLock { _ = $0.pending.removeValue(forKey: ticket) }
    }

    /// Whether the write queued with `ticket` for the file at `url` was queued before the last switch-off began (`begin`)
    /// and runs after its clear, over or not: the question it saves was forgotten with the rest, and writing it now would
    /// put it back (`QuestionHistory.update`, under `QuestionHistory.fileLock`).
    static func forgotten(_ ticket: Int, at url: URL) -> Bool {
        state.withLock { state in state.floors[key(url)].map { $0.cleared && ticket <= $0.older } ?? false }
    }

    /// Whether one is going on for the file at `url`.
    static func isOn(_ url: URL) -> Bool {
        state.withLock { $0.offs[key(url)] != nil }
    }

    /// The file at `url` written (`QuestionHistory.writeHeld`, under `QuestionHistory.fileLock`), with a question in it or
    /// none, by the write queued with the ticket `queued` (nil: made at once, the latest). One queued before the switch-off
    /// began changes nothing. None: the questions it had are gone (the switch-off's clear: over if the switch is saved
    /// off too). One after that: asked with "Remember" on again, so the switch-off is over. One before the clear (asked
    /// just before the switch, or the merge of a commit past its checks) changes nothing.
    static func written(_ url: URL, questions: Bool, queued: Int? = nil) {
        state.withLock { state in
            let key = key(url)
            guard var off = state.offs[key], queued.map({ $0 > off.older }) ?? true else { return }
            if questions {
                if off.cleared { state.offs[key] = nil }
            } else {
                off.cleared = true
                state.floors[key]?.cleared = true
                state.offs[key] = off.saved ? nil : off
            }
        }
    }

    /// The save of "Remember" off in the config file at `url` failed (`SettingsStore.save`: Settings shows it on again).
    /// Every switch-off saved there ends with its clear (at once if that is done): turned on again, as if saved.
    static func saveFailed(_ url: URL) {
        configSaved(url, remember: false)
    }

    /// "Remember" switched on in Settings (`SettingsStore.setRememberQuestions`), saved or not (nothing may be left to save:
    /// it is what the config file has): every switch-off of the config file at `url` is cancelled once its clear is done.
    static func switchedOn(_ url: URL) {
        configSaved(url, remember: false)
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
    /// the file, "Remember" off in the config): ended then, unless a write queued for the file hasn't run yet: one queued
    /// before it began (a question's save queued after an older Clear would put a question back), or its own clear (an
    /// empty file before it isn't the end: turned on again meanwhile, a run would restore iCloud's questions only for
    /// that clear to delete them, and the next run to take that for a Clear).
    static func holds(_ url: URL, complete: Bool) -> Bool {
        state.withLock { state in
            let key = key(url)
            guard state.offs[key] != nil else { return false }
            guard complete, !state.pending.values.contains(key) else { return true }
            state.offs[key] = nil
            return false
        }
    }
}
