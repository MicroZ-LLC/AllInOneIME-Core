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
        if let former, former !== session { former.dropDraftSoon() }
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
        gone?.dropDraftSoon()
    }
}

struct DraftPlace {
    var field: WireField
    var context: WireContext?
    var number: Int
}

extension WireServer {
    public func dropKeptDraft() { environment.drafts.dropAll() }

    func passwordFieldFocused() {
        environment.host.passwordFieldFocused()
        dropKeptDraft()
    }
}

extension ComposerSession {
    var draftMayWait: Bool { !textStaysHere && context.map(Self.tellsPlace) ?? false }

    private static func tellsPlace(_ context: WireContext) -> Bool {
        context.after != nil || context.before.isEmpty && context.selText.isEmpty && context.selection?.isEmpty ?? true
    }

    func draftWaits() {
        guard input.keepsDraft else { return draftPlace = nil }
        input.holdKeptDraft()
        guard draftPlace == nil else { return }
        draftsKept += 1
        draftPlace = DraftPlace(field: field, context: context, number: draftsKept)
        drafts?.keeps(self)
        host.later(InputSession.keptDraftLife) { [weak self, number = draftsKept] in
            self?.whenAlive { [weak self] in
                if let self, draftPlace?.number == number { dropDraft() }
            }
        }
        log("session \(sid): the focus left: what is being typed is kept for the field")
    }

    func draftFocused() {
        drafts?.focused(self)
        guard let place = draftPlace else { return }
        guard place.field == field, !textStaysHere else { return dropDraft() }
        askField { [weak self] context in
            guard let self, draftPlace?.number == place.number else { return }
            send(settleDraft(context))
        }
    }

    func settleDraft(_ now: WireContext?) -> [Output] {
        guard let place = draftPlace, isFocused else { return [] }
        guard place.field == field, !textStaysHere, Self.isSamePlace(place.context, now) else {
            dropDraft()
            return []
        }
        draftPlace = nil
        log("session \(sid): back in the field: the draft kept shows again")
        return outputs { input.releaseKeptDraft() }
    }

    func dropDraft() {
        guard draftPlace != nil else { return }
        draftPlace = nil
        log("session \(sid): the draft kept is dropped")
        _ = outputs { input.dropsKeptDraft() }
    }

    func dropDraftSoon() { whenAlive { [self] in dropDraft() } }

    static func isSamePlace(_ left: WireContext?, _ now: WireContext?) -> Bool {
        guard let left, let now, tellsPlace(left), tellsPlace(now), left.selText == now.selText else { return false }
        if let before = left.selection, let after = now.selection, before != after { return false }
        let shared = min(left.before.utf16.count, now.before.utf16.count)
        let isCut = shared >= FieldLimits.maxContextBefore - 1
        guard isCut || left.selection != nil && now.selection != nil || left.before == now.before else { return false }
        guard shared > 0 else { return left.before.isEmpty && now.before.isEmpty }
        return left.before.utf16.suffix(shared).elementsEqual(now.before.utf16.suffix(shared))
    }
}
