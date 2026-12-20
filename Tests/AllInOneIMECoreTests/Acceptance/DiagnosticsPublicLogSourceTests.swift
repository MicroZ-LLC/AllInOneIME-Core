import Foundation
import Testing

struct DiagnosticsPublicLogSourceTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static let call = try! NSRegularExpression(
        pattern: #"\b(?:[A-Za-z_][A-Za-z0-9_]*\.)*(?:log|logger)\.(?:error|notice|info|debug|warning|fault|critical|trace)\("#)
    static let errorName = #"(?:error|err|failure|[a-z][A-Za-z0-9]*Error)"#
    static let flagged = try! NSRegularExpression(pattern: "^\\s*(?:" + [
        errorName,
        "String\\((?:describing|reflecting):\\s*\(errorName)\\)",
        "\(errorName)\\.(?:localizedDescription|errorDescription|message)",
        "(?:[A-Za-z_][A-Za-z0-9_]*\\.)*describe\\(\(errorName)\\)",
    ].joined(separator: "|") + ")\\s*$")

    static func argument(_ text: [Character], from start: Int) -> (text: String, end: Int) {
        var modes: [Bool] = [false]
        var depths: [Int] = [1]
        var i = start
        while i < text.count {
            let c = text[i]
            if modes.last == true {
                if c == "\\", i + 1 < text.count {
                    if text[i + 1] == "(" {
                        modes.append(false)
                        depths.append(1)
                        i += 2
                        continue
                    }
                    i += 2
                    continue
                }
                if c == "\"" { modes.removeLast() }
            } else {
                if c == "\"" {
                    modes.append(true)
                } else if c == "(" {
                    depths[depths.count - 1] += 1
                } else if c == ")" {
                    depths[depths.count - 1] -= 1
                    if depths.last == 0 {
                        if depths.count == 1 { return (String(text[start..<i]), i) }
                        depths.removeLast()
                        modes.removeLast()
                    }
                }
            }
            i += 1
        }
        return (String(text[start...]), text.count)
    }

    static func interpolations(_ source: String) -> [String] {
        let text = Array(source)
        var found: [String] = []
        var i = 0
        var inString = false
        while i < text.count {
            let c = text[i]
            if inString, c == "\\", i + 1 < text.count, text[i + 1] == "(" {
                let (inner, end) = argument(text, from: i + 2)
                found.append(inner)
                found += interpolations(inner)
                i = end + 1
                continue
            }
            if inString, c == "\\" {
                i += 2
                continue
            }
            if c == "\"" { inString.toggle() }
            i += 1
        }
        return found
    }

    static func isFlagged(_ interpolation: String) -> Bool {
        let trimmed = interpolation.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("private:") || trimmed.contains("privacy: .private") { return false }
        return flagged.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil
    }

    static func publicErrorDescriptions() throws -> [String] {
        let sources = root.appendingPathComponent("Sources")
        guard let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else { return [] }
        var hits: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            let text = Array(source)
            let utf16 = source.utf16
            for match in call.matches(in: source, range: NSRange(location: 0, length: utf16.count)) {
                let prefix = String(utf16.prefix(match.range.upperBound)) ?? ""
                let start = prefix.count
                let line = prefix.split(separator: "\n", omittingEmptySubsequences: false).count
                let (inside, _) = argument(text, from: start)
                for inner in interpolations(inside) where isFlagged(inner) {
                    hits.append("\(file.path.replacingOccurrences(of: root.path + "/", with: "")):\(line): \\(\(inner))")
                }
            }
        }
        return hits.sorted()
    }

    @Test func noLogCallPutsAnErrorsDescriptionInThePublicLog() throws {
        let hits = try Self.publicErrorDescriptions()
        #expect(hits.isEmpty, "\(hits.count) log calls put an error's description in the public log:\n\(hits.joined(separator: "\n"))")
    }

    @Test func theCheckFlagsDescriptionsAndNotKinds() {
        for flagged in ["error", " error ", "String(describing: error)", "error.localizedDescription", "describe(error)",
                        "Self.describe(error)", "underlyingError", "err", "failure", "error.message"] {
            #expect(Self.isFlagged(flagged), "not flagged: \(flagged)")
        }
        for allowed in ["type(of: error)", "String(describing: type(of: error))", "errorKind(error)", "Self.kind(error)",
                        "private: error.localizedDescription", "error.localizedDescription, privacy: .private", "request",
                        "errors.count"] {
            #expect(!Self.isFlagged(allowed), "flagged: \(allowed)")
        }
        let sample = #"log.error("a (\(x)) failed: \(String(describing: error)) \(type(of: error))")"#
        let found = Self.interpolations(String(sample.dropFirst("log.error(".count)))
        #expect(found == ["x", "String(describing: error)", "type(of: error)"], "\(found)")
    }
}
