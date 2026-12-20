import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079SettingsWritersRoundTripAcceptanceTests {
    typealias Rig = Quality079SettingsWritersRig
    typealias Writer = Rig.Writer

    enum Kept: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case unknownTopLevel
        case oddKeys
        case unknownInAppProfile
        case unknownInProvider
        case unknownInCommand
        case unknownInOtherObject
        case knownNotOwned
        var testDescription: String { rawValue }

        static let oddNames: Set<String> = ["//", "", "未来的键", "未来", "TypeOut", "NoAI"]

        static func of(_ path: [String]) -> Kept {
            if path.contains(where: { oddNames.contains($0) }) { return .oddKeys }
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

    @Test(arguments: [Writer.configChange, .settingsSave, .aiConfigApplying])
    func aKeyWrittenTwiceReadsAsTheWriterLeftIt(_ writer: Writer) throws {
        let place = try Rig.Place("dup-\(writer.rawValue)", sync: false)
        let key: String = switch writer {
        case .configChange: "menuBarIcon"
        case .settingsSave: "typeOut"
        default: "useSelection"
        }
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
