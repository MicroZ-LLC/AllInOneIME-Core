import Foundation

extension TypeOut {
    public protocol Field: AnyObject {
        var caret: Int? { get }
        var length: Int? { get }
        func read(_ range: NSRange) -> String?
        func type(_ text: String)
        func replace(_ range: NSRange, with text: String)
    }

    public struct Typist {
        public enum Progress: Equatable, Sendable { case typed, waiting, done }
        enum Look: Equatable { case asTyped, notFixed, inserted, moved, changed }

        public private(set) var typing: Typing
        public let start: Int
        let lengthBefore: Int?
        public private(set) var mistakes: Bool
        public private(set) var proven: Bool
        public private(set) var fieldFailed = false
        public private(set) var failure: String?
        private var checked = 0
        private var lastFix: (before: Typing, with: String)?
        private var waits = 0
        private var stopStage = StopStage.start
        public static let patience = 6

        public init(_ runs: [Run], start: Int, length: Int? = nil, proven: Bool = false) {
            typing = Typing(runs)
            self.start = start
            lengthBefore = length
            mistakes = runs.contains { $0.isSlip }
            self.proven = proven
        }

        public var nextDelay: Double? { typing.nextDelay }
        public var isDone: Bool { typing.isDone && lastFix == nil }
        public var rest: String { typing.rest }
        private var pending: Bool { lastFix != nil || typing.inSlip }

        public mutating func step(in field: Field) -> Progress {
            if pending {
                let look = look(field)
                if look != .asTyped {
                    if waits < Self.patience {
                        waits += 1
                        return .waiting
                    }
                    settle(look, in: field)
                } else if lastFix != nil {
                    proven = true
                }
                (waits, lastFix) = (0, nil)
            }
            guard !typing.isDone else { return .done }
            if typing.startsSlip {
                if mistakes, look(field) == .asTyped, proven || typing.probe() { checked = typing.length } else { typing.skipSlip() }
            }
            let before = typing
            guard let (edit, _) = typing.next() else { return .done }
            switch edit {
            case let .type(character):
                field.type(character)
            case let .replace(location, length, with, _):
                field.replace(NSRange(location: start + location, length: length), with: with)
                lastFix = (before, with)
            }
            return .typed
        }

        public mutating func stop(insertingRest: Bool, in field: Field, wait: () -> Void = {}) -> String {
            while true {
                if let rest = stopping(insertingRest: insertingRest, in: field) { return rest }
                wait()
            }
        }

        public mutating func stopping(insertingRest: Bool, in field: Field, waiting: Bool = true) -> String? {
            if stopStage == .start { (stopStage, waits) = (pending ? .checking : .dropping, 0) }
            if stopStage == .checking {
                let look = look(field)
                if look != .asTyped, waiting, waits < Self.patience { return waited() }
                if look != .asTyped { settle(look, in: field) } else if lastFix != nil { proven = true }
                (lastFix, stopStage, waits) = (nil, .dropping, 0)
            }
            if stopStage == .dropping { stopStage = dropTypo(in: field) ? .checkingDrop : .done }
            if stopStage == .checkingDrop {
                let look = look(field)
                if look != .asTyped, waiting, waits < Self.patience { return waited() }
                if look == .notFixed || look == .inserted { settle(look, in: field) }
                (lastFix, stopStage) = (nil, .done)
            }
            return insertingRest ? typing.rest : ""
        }

        enum StopStage { case start, checking, dropping, checkingDrop, done }

        private mutating func waited() -> String? {
            waits += 1
            return nil
        }

        private mutating func dropTypo(in field: Field) -> Bool {
            guard typing.inSlip else { return false }
            let before = typing
            var dropped = typing
            guard case let .replace(location, length, with, replacing)? = dropped.dropTypo() else {
                typing = dropped
                return false
            }
            let range = NSRange(location: start + location, length: length)
            guard read(field, range) == replacing else {
                typing.keepTyped()
                return false
            }
            field.replace(range, with: with)
            (typing, lastFix) = (dropped, (before, with))
            return true
        }

        func look(_ field: Field) -> Look {
            let from = min(checked, typing.length)
            let caret = field.caret
            let length = field.length
            func long(_ typed: Typing, _ extra: Int = 0) -> Bool {
                lengthBefore.map { length == nil || length == $0 + typed.length + extra } ?? true
            }
            let asTyped =
                read(field, NSRange(location: start + from, length: typing.length - from)) == typing.text(from: from)
                && long(typing)
            if asTyped && caret == start + typing.length { return .asTyped }
            if let (before, with) = lastFix, before.length >= from {
                let shown = before.text(from: from)
                let span = before.length - from
                if caret == start + before.length, long(before),
                    read(field, NSRange(location: start + from, length: span)) == shown
                {
                    return .notFixed
                }
                let width = with.utf16.count
                if width > 0, caret == start + before.length + width, long(before, width),
                    read(field, NSRange(location: start + from, length: span + width)) == shown + with
                {
                    return .inserted
                }
            }
            return asTyped ? .moved : .changed
        }

        private func read(_ field: Field, _ range: NSRange) -> String? {
            range.length == 0 ? "" : field.read(range)
        }

        private mutating func settle(_ look: Look, in field: Field) {
            mistakes = false
            switch look {
            case .asTyped:
                break
            case .notFixed, .inserted:
                guard let (before, with) = lastFix else { break }
                typing = before
                typing.keepTyped(adding: look == .inserted ? with : "")
                fieldFailed = true
                failure =
                    look == .inserted
                    ? "a typo's fix went in at the caret: replacement range ignored"
                    : "a typo's fix wasn't taken"
            case .moved:
                var dropped = typing
                if case let .replace(location, length, with, replacing)? = dropped.dropTypo() {
                    let range = NSRange(location: start + location, length: length)
                    guard read(field, range) == replacing else {
                        typing.keepTyped()
                        break
                    }
                    field.replace(range, with: with)
                }
                typing = dropped
            case .changed:
                let from = min(checked, typing.length)
                var dropped = typing
                _ = dropped.dropTypo()
                let should = dropped.text(from: from)
                guard let caret = field.caret, caret >= start + from, caret - (start + from) <= should.utf16.count + 16,
                    !should.isEmpty || caret > start + from,
                    read(field, NSRange(location: start + from, length: caret - start - from)) != nil
                else {
                    typing.keepTyped()
                    break
                }
                if should.isEmpty {
                    let before = dropped.text(from: 0).suffix(1).description
                    let width = before.utf16.count
                    guard width > 0, !before.contains(where: \.isNewline) else { typing.keepTyped(); break }
                    field.replace(NSRange(location: start + from - width, length: caret - start - from + width), with: before)
                } else {
                    field.replace(NSRange(location: start + from, length: caret - start - from), with: should)
                }
                typing = dropped
            }
        }
    }
}
