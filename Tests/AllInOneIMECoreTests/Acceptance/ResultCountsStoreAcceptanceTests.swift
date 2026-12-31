import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ResultCountsStoreAcceptanceTests {
    enum Play: String, CaseIterable, Sendable {
        case takenBack, typedAfter, closed, undoOnScreen, ownText, reply, selection

        var keys: [KeyEvent] {
            switch self {
            case .takenBack, .reply, .selection: [RCField.one, RCField.undo, RCField.undo]
            case .typedAfter: [RCField.one, RCField.letter, RCField.undo]
            case .closed: [FakeHost.escape, FakeHost.escape, RCField.undo]
            case .undoOnScreen: [RCField.undo, RCField.one, RCField.undo]
            case .ownText: [RCField.zero, RCField.undo]
            }
        }

        func run(_ field: RCField) throws -> [String] {
            switch self {
            case .reply: try field.askReply()
            case .selection: try field.rewriteSelection()
            default: try field.rig.ask()
            }
            return keys.map { key in "\(field.host.press(key)) \(field.host.document) \(field.rig.texts)" }
        }
    }

    @Test(arguments: Play.allCases)
    func theFieldAndCommandZAreTheSameWithTheSwitchOnAndOff(_ play: Play) async throws {
        try await withInterfaceLanguage("en") {
            let (on, off, unset) = (RCField(on: true), RCField(on: false), RCField(on: nil))
            let counted = try play.run(on)
            #expect(try play.run(off) == counted)
            #expect(try play.run(unset) == counted)
            #expect(on.names.isEmpty == (play == .closed || play == .ownText), "\(on.store.counts)")
            #expect(off.nothingStored && unset.nothingStored, "\(off.defaults.written) \(unset.defaults.written)")
        }
    }

    @Test func theSwitchIsReadEachTime() async throws {
        try await RCField.inEnglish(on: nil) { field in
            try field.insert()
            #expect(field.nothingStored)
            field.host.press(RCField.letter)
            field.defaults.turn(true)
            try field.insert()
            #expect(field.tally() == RCTally(inserted: 1), "\(field.store.counts)")
            field.defaults.turn(false)
            let (kept, writes) = (field.defaults.data(forKey: ResultCountStore.countsKey), field.defaults.written.count)
            field.host.press(RCField.undo)
            try field.insert()
            #expect(field.defaults.data(forKey: ResultCountStore.countsKey) == kept && field.defaults.written.count == writes)
        }
    }

    @Test func anotherStoreOnTheSameDefaultsReadsAndAddsToTheSameCounts() async throws {
        try await RCField.inEnglish { field in
            try field.insert()
            field.host.press(RCField.undo)
            #expect(RCField.tally(in: ResultCountStore(defaults: field.defaults)) == RCTally(inserted: 1, takenBack: 1))
            try RCField(on: true, defaults: field.defaults).insert()
            #expect(RCField.tally(in: ResultCountStore(defaults: field.defaults)) == RCTally(inserted: 2, takenBack: 1))
        }
    }

    @Test func storesCountingAtTheSameTimeLoseNothing() {
        let (defaults, threads, times) = (RCDefaults(), 8, 200)
        defaults.turn(true)
        let before = ResultCountStore(defaults: defaults)
        DispatchQueue.concurrentPerform(iterations: threads) { thread in
            let store = ResultCountStore(defaults: defaults)
            for _ in 0..<times {
                store.count("improve") { $0.inserted += 1 }
                store.count(thread.isMultiple(of: 2) ? "reply" : "own") { $0.takenBack += 1 }
            }
        }
        for store in [before, ResultCountStore(defaults: defaults)] {
            #expect(RCField.tally(in: store) == RCTally(inserted: threads * times), "\(store.counts)")
            for name in ["reply", "own"] {
                #expect(RCField.tally(name, in: store) == RCTally(takenBack: threads / 2 * times), "\(store.counts)")
            }
        }
    }

    func leaves(_ value: Any, _ keys: inout [String]) throws -> [Int] {
        if let object = value as? [String: Any] {
            keys += object.keys
            return try object.values.flatMap { try leaves($0, &keys) }
        }
        if let list = value as? [Any] { return try list.flatMap { try leaves($0, &keys) } }
        return [try #require(value as? Int, "something other than a whole number is stored: \(value)")]
    }

    @Test func whatIsStoredHoldsNoTextNameAppOrTime() async throws {
        try await RCField.inEnglish { field in
            field.world.config.presetCommands["improve"] = PresetOverride(name: "polish")
            for (command, name) in [("@polish see you at 3", "improve"), ("@tidy see you at 3", "own")] {
                field.host.document = ""
                field.rig.leaveAndComeBack()
                try field.rig.ask(command)
                field.host.press(RCField.one)
                field.host.press(RCField.undo)
                #expect(field.tally(name) == RCTally(inserted: 1, takenBack: 1), "\(field.store.counts)")
            }
            try field.insert(.reply)
            #expect(field.names == ["improve", "reply", "own"] && Set(field.defaults.written) == [ResultCountStore.countsKey])
            let data = try #require(field.defaults.data(forKey: ResultCountStore.countsKey))
            let stored = String(decoding: data, as: UTF8.self).lowercased()
            let secrets = [KRRig.original, "say yes", RCField.app, "com.example", "tidy", "straighten", "polish"]
                + KRRig.versions + RCField.replies
            for secret in secrets { #expect(!stored.contains(secret.lowercased()), "\(secret) is stored: \(stored)") }
            var keys: [String] = []
            let numbers = try leaves(try JSONSerialization.jsonObject(with: data), &keys)
            #expect(numbers.allSatisfy { (0...1).contains($0) } && !keys.contains { $0.contains(where: \.isNumber) }, "\(stored)")
        }
    }
}
