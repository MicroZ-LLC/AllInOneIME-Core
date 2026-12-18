import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 10 (7-G8): one table over every writer of config.json (the rig's `Writer`) × what it
/// must keep (`Kept`). From the rich file written by hand, each writer makes its own change (checked: a row can't pass
/// by not writing), and every value it does not own comes back exactly: unknown keys at every level the product has
/// objects (top level, an app's profile, a provider's entry, a custom or preset AI command, the other objects it
/// rewrites), every JSON type (a fraction, an integer beyond 2^53, null, empty object and array), odd keys (Unicode,
/// the empty key, a twin in another case, a comment key "//"), and known keys it doesn't own with values the product
/// would not write (an old default, a value clamped on read, the wrong type, a value this version doesn't know).
///
/// The file's form: key order, spacing and a number's spelling may change (2.0 may come back as 2: the same value);
/// nothing pins them. What is pinned: the file stays a JSON object, and a second identical write leaves it byte for byte
/// as the first did (idempotence).
struct Quality079SettingsWritersRoundTripAcceptanceTests {
    typealias Rig = Quality079SettingsWritersRig
    typealias Writer = Rig.Writer

    /// What a row checks: one kind of value of the rich file.
    enum Kept: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// A top-level key this version doesn't know, of each JSON type.
        case unknownTopLevel
        /// The comment key, the empty key, a Unicode key and a key that differs from a known one only in case, anywhere.
        case oddKeys
        /// An unknown field inside `appProfiles.<bundle>`, and app entries the product skips on read.
        case unknownInAppProfile
        /// An unknown field inside a provider's entry (`openai`, `anthropic`).
        case unknownInProvider
        /// An unknown field inside a custom command or a preset AI command, and a command of a type this version doesn't know.
        case unknownInCommand
        /// An unknown field inside the other objects a writer rewrites (`redaction`, `iCloudSync`, an extension source).
        case unknownInOtherObject
        /// The known keys the writer doesn't own, each with its exact value.
        case knownNotOwned
        var testDescription: String { rawValue }

        static let oddNames: Set<String> = ["//", "", "未来的键", "未来", "TypeOut", "NoAI"]

        static func of(_ path: [String]) -> Kept {
            if path.contains(where: { oddNames.contains($0) }) { return .oddKeys }
            // Every unknown key of the rich file is named "future…", or sits inside one.
            let isUnknown = path.contains { $0.hasPrefix("future") }
            switch path.first {
            case "appProfiles":
                if isUnknown || ["COM.EXAMPLE.ALPHA", "not a bundle id"].contains(path.dropFirst().first ?? "") { return .unknownInAppProfile }
            case "openai", "anthropic": if isUnknown { return .unknownInProvider }
            case "customCommands", "presetCommands":
                if isUnknown || path.dropFirst().first == "[2]" { return .unknownInCommand }
            case "redaction", "iCloudSync", "extensionSources": if isUnknown { return .unknownInOtherObject }
            default: if isUnknown { return .unknownTopLevel }
            }
            return .knownNotOwned
        }
    }

    static var rows: [(Writer, Kept)] { Writer.allCases.flatMap { w in Kept.allCases.map { (w, $0) } } }

    /// Each writer once on the rich file: its change made, and every value of the kind `kept` it doesn't own as it was.
    @Test(arguments: rows)
    func aWriterKeepsWhatItDoesNotOwn(_ writer: Writer, _ kept: Kept) throws {
        let place = try Rig.Place("\(writer.rawValue)-\(kept.rawValue)", sync: writer == .iCloudSyncRun)
        let before = try place.file()
        try #require(Rig.leaves(before).keys.contains { Kept.of($0) == kept }, "setup: the rich file has no \(kept) value")
        try writer.run(place)
        let after = try #require(try? place.file() as? [String: Any], "\(writer) left config.json not a JSON object")
        #expect(writer.applied(after, place), "\(writer): its own change isn't in the file")
        let lost = Rig.lost(before, after, ownedBy: [writer]).filter { line in
            Rig.leaves(before).keys.contains { Kept.of($0) == kept && line.hasPrefix(Rig.shown($0) + ":") }
        }
        #expect(lost.isEmpty, Comment(rawValue: "\(writer) / \(kept): changed or dropped what it doesn't own:\n" + lost.joined(separator: "\n")))
    }

    /// The same write made again changes nothing more: the file is byte for byte as the first write left it.
    @Test(arguments: Writer.allCases)
    func aSecondIdenticalWriteIsByteStable(_ writer: Writer) throws {
        let place = try Rig.Place("again-\(writer.rawValue)", sync: writer == .iCloudSyncRun)
        try writer.run(place)
        let first = try Data(contentsOf: place.url)
        try #require(writer.applied(try place.file(), place), "setup: \(writer)'s first write isn't in the file")
        if writer == .aiConfigUndo { place.undoSawApply = false }
        try writer.run(place)
        let second = try Data(contentsOf: place.url)
        #expect(second == first, Comment(rawValue: "\(writer): a second identical write changed the file:\n--- first\n"
                + String(decoding: first, as: UTF8.self) + "\n--- second\n" + String(decoding: second, as: UTF8.self)))
    }

    // MARK: - Duplicate keys

    /// Today: Apple's JSONSerialization and JSONDecoder read the FIRST of two members with one key (probed 2026-12-17);
    /// `JSONFileText.patched` writes into the LAST one ("A key written twice: its last", AIConfigFile.swift). Pinned
    /// only what is safe whatever the reader: a writer's change of a key the file has twice is what the product reads
    /// back afterwards, and an unrelated duplicated key reads as it did. The file stays valid JSON.
    @Test(arguments: [Writer.configChange, .settingsSave, .aiConfigApplying])
    func aKeyWrittenTwiceReadsAsTheWriterLeftIt(_ writer: Writer) throws {
        let place = try Rig.Place("dup-\(writer.rawValue)", sync: false)
        let key: String = switch writer {
        case .configChange: "menuBarIcon"
        case .settingsSave: "typeOut"
        default: "useSelection"
        }
        // The key it changes, and an unknown one, each twice: the first as the rich file has it, then another value.
        let other = writer == .configChange ? "true" : "false"
        var text = String(decoding: place.original, as: UTF8.self)
        let tail = text.range(of: "\n}", options: .backwards)!
        text.replaceSubrange(tail, with: ",\n  \"futureDuplicate\" : \"second\",\n  \"\(key)\" : \(other)\n}")
        text = text.replacingOccurrences(of: "{\n", with: "{\n  \"futureDuplicate\" : \"first\",\n", options: .anchored)
        try Data(text.utf8).write(to: place.url)
        let duplicateBefore = try place.file() as? [String: Any]
        try writer.run(place)
        let after = try #require(try? place.file() as? [String: Any], "\(writer) left config.json not a JSON object")
        #expect(writer.applied(after, place), "\(writer): with \(key) written twice, its change isn't what is read back")
        #expect(after["futureDuplicate"] as? String == duplicateBefore?["futureDuplicate"] as? String)
    }
}
