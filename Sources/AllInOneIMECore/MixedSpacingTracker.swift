import Foundation

public struct MixedSpacingTracker: Equatable, Sendable {
    public enum Seen: Equatable, Sendable { case spacedByUser, unspaced, kept, refused }

    public private(set) var afterEnglishPick = false
    public private(set) var refusedHere = false
    private var typedSpace = false
    private var englishBeforeSpace = false
    private var sinceOurSpace: Int?
    private var unconfirmed = false
    private var ourSpaceAfterEnglish = false

    public init() {}

    public mutating func put(_ text: String, picked: Bool, spaceAdded: Bool, before: String?) -> Seen? {
        guard !text.isEmpty else { return nil }
        if text == " ", !picked { return typedOneSpace() }
        var seen: Seen?
        if refusedHere {
            (refusedHere, sinceOurSpace) = (false, nil)
            if picked, text.first != " ",
                MixedSpacing.isEdge(before: before, afterEnglishPick: ourSpaceAfterEnglish, picked: text)
            {
                seen = .refused
            }
        } else if picked, !spaceAdded {
            seen = edge(text, before: before)
        }
        if unconfirmed, seen != .refused { seen = .kept }
        typedSpace = false
        if spaceAdded {
            (sinceOurSpace, ourSpaceAfterEnglish) = (text.count - 1, afterEnglishPick)
        } else if let since = sinceOurSpace {
            sinceOurSpace = since + text.count
        }
        unconfirmed = spaceAdded
        afterEnglishPick = picked && MixedSpacing.isEnglishCandidate(String(text.drop { $0 == " " }))
        return seen
    }

    public mutating func backspace() {
        (typedSpace, afterEnglishPick) = (false, false)
        if refusedHere {
            (refusedHere, sinceOurSpace) = (false, nil)
        } else if let since = sinceOurSpace {
            if since > 0 {
                sinceOurSpace = since - 1
            } else {
                (sinceOurSpace, refusedHere, unconfirmed) = (nil, true, false)
            }
        }
    }

    public mutating func moved() { self = MixedSpacingTracker() }

    private mutating func typedOneSpace() -> Seen? {
        if refusedHere { (refusedHere, sinceOurSpace) = (false, nil) }
        (typedSpace, englishBeforeSpace, afterEnglishPick) = (true, afterEnglishPick, false)
        if let since = sinceOurSpace { sinceOurSpace = since + 1 }
        defer { unconfirmed = false }
        return unconfirmed ? .kept : nil
    }

    private func edge(_ text: String, before: String?) -> Seen? {
        if typedSpace {
            let written = before.map { String($0.dropLast()) }
            return MixedSpacing.isEdge(before: written, afterEnglishPick: englishBeforeSpace, picked: text) ? .spacedByUser : nil
        }
        return MixedSpacing.isEdge(before: before, afterEnglishPick: afterEnglishPick, picked: text) ? .unspaced : nil
    }
}
