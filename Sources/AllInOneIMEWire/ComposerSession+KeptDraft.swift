import AllInOneIMECore
import Foundation

final class DraftKeeper: @unchecked Sendable {
    private let lock = NSLock()
    private weak var owner: ComposerSession?

    func keeps(_ session: ComposerSession) {
        let former = lock.guarded { () -> ComposerSession? in
            defer { owner = session }
            return owner
        }
        if let former, former !== session { former.dropKeptDraftSoon() }
    }

    func focused(_ session: ComposerSession) { drop { $0.peer.pid == session.peer.pid && $0 !== session } }

    func typedIn(_ session: ComposerSession) { drop { $0 !== session } }

    func dropAll() { drop { _ in true } }

    private func drop(where goes: (ComposerSession) -> Bool) {
        let gone = lock.guarded { () -> ComposerSession? in
            guard let owner, goes(owner) else { return nil }
            defer { self.owner = nil }
            return owner
        }
        gone?.dropKeptDraftSoon()
    }
}

struct KeptDraft {
    var field: WireField
    var context: WireContext?
    var asked: UInt32?
    var number: Int
}

extension WireServer {
    public func dropKeptDraft() { environment.drafts.dropAll() }

    func passwordFieldFocused() {
        environment.host.keptResults?.clear()
        dropKeptDraft()
    }
}

extension ComposerSession {
    func keepDraft() -> Bool {
        guard !field.keepsNothing, !textStaysHere, context?.after != nil, composer.keepsDraftForField() else { return false }
        keptDrafts += 1
        keptDraft = KeptDraft(field: field, context: context, asked: nil, number: keptDrafts)
        drafts?.keeps(self)
        host.later(InputSession.keptDraftLife) { [weak self, number = keptDrafts] in
            guard let session = self else { return }
            session.whenAlive { if session.keptDraft?.number == number { session.dropKeptDraft() } }
        }
        log("session \(sid): the focus left: what is being typed is kept for the field")
        return true
    }

    func draftFocused() {
        drafts?.focused(self)
        guard let keptDraft else { return }
        guard keptDraft.field == field, !field.keepsNothing, !textStaysHere else { return dropKeptDraft() }
        self.keptDraft?.asked = askField()
    }

    func draftRead(_ context: WireContext?, answering read: UInt32?) -> [Output] {
        guard let read, read == keptDraft?.asked else { return [] }
        return settleKeptDraft(context)
    }

    func settleKeptDraft(_ now: WireContext?) -> [Output] {
        guard let kept = keptDraft, isFocused else { return [] }
        guard kept.field == field, !field.keepsNothing, !textStaysHere, Self.isSamePlace(kept.context, now) else {
            dropKeptDraft()
            return []
        }
        keptDraft = nil
        log("session \(sid): back in the field: the draft kept shows again")
        return panelNow()
    }

    func dropKeptDraft() {
        guard keptDraft != nil else { return }
        keptDraft = nil
        log("session \(sid): the draft kept is dropped")
        for effect in composer.appTookMarkedText() where effect != .hidePanel { host.perform(effect, in: self) }
    }

    func dropKeptDraftSoon() { whenAlive { [self] in dropKeptDraft() } }

    static func isSamePlace(_ left: WireContext?, _ now: WireContext?) -> Bool {
        guard let left, let now, left.after != nil, now.after != nil, left.selText == now.selText else { return false }
        if let before = left.selection, let after = now.selection, before != after { return false }
        let shared = min(left.before.utf16.count, now.before.utf16.count)
        let isCut = shared >= FieldLimits.maxContextBefore - 1
        guard isCut || left.selection != nil && now.selection != nil || left.before == now.before else { return false }
        guard shared > 0 else { return left.before.isEmpty && now.before.isEmpty }
        return left.before.utf16.suffix(shared).elementsEqual(now.before.utf16.suffix(shared))
    }
}
