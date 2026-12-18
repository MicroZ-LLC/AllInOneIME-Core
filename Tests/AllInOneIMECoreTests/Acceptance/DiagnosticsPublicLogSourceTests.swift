import Foundation
import Testing

// Row 6 of the 0.7.9 quality plan (2-F6): the core's log is public (`Platform/Apple/OSLog.swift` writes every message
// `privacy: .public`, `log show` and a sysdiagnose read it), and an error's description is text from outside (a server's
// message, a path, a script's output). Decided: logged error descriptions are marked private. The plan's grep, as a test.
//
// What is checked, in every Swift file under Sources/: each call `<…>log.<level>(…)` or `<…>logger.<level>(…)` (level:
// error, notice, info, debug, warning, fault, critical, trace), its whole argument (over several lines too), each string
// interpolation `\(…)` in it. Flagged: an interpolation of an error itself (`\(error)`, `\(err)`, `\(failure)`,
// `\(someError)`), of `String(describing:)` / `String(reflecting:)` of one, of its `localizedDescription`,
// `errorDescription` or `message`, or of `describe(<error>)`. Not flagged: `type(of: error)`, `errorKind(error)`, any other
// function of it (a kind, a code), and an interpolation marked private (`\(private: …)`, `privacy: .private`).
// Known limits: a description put in a variable first and the variable logged; a message built with `+` from a
// variable; a log through a closure of another name (the Wire module's `environment.log`); an error variable of another
// name (`e`, `problem`). The app's own 47 sites (Sources/AllInOneIME…) are in the app's repository, not here.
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

    /// The text from `start` (just after an opening parenthesis) to its closing one: string literals and their
    /// interpolations followed, so a parenthesis in a literal doesn't count.
    static func argument(_ text: [Character], from start: Int) -> (text: String, end: Int) {
        // Each level: true inside a string literal, false in code; an interpolation is code inside a literal.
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
                        modes.removeLast()  // back in the literal
                    }
                }
            }
            i += 1
        }
        return (String(text[start...]), text.count)
    }

    /// The interpolations' contents in a call's argument.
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

    /// Every log call with an error's description in it, "file:line: interpolation".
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

    /// The check itself: what it flags and what it lets through.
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
