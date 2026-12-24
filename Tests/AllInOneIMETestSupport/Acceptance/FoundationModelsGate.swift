import Foundation

public enum FoundationModelsGate {
    public static let symbols = ["FoundationModels", "SystemLanguageModel", "LanguageModelSession", "GenerationOptions",
                                 "Transcript", "LanguageModelError", "FoundationModelsBackend"]

    public struct Scan: Sendable {
        public var files = 0
        public var uses = 0
        public var offences: [String] = []

        public init() {}
    }

    public static func scan(_ folder: URL) throws -> Scan {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var scan = Scan()
        scan.files = files.count
        for file in files {
            try check(String(contentsOf: file, encoding: .utf8), name: file.lastPathComponent, into: &scan)
        }
        return scan
    }

    public static func check(_ text: String, name: String, into scan: inout Scan) {
        let lines = text.components(separatedBy: "\n")
        var gate: [String] = []
        var available = false
        var depth = 0, availableDepth = Int.max
        for (number, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") { gate.append(trimmed) }
            if trimmed.hasPrefix("#elseif ") || trimmed == "#else" || trimmed.hasPrefix("#else ") {
                if !gate.isEmpty { gate[gate.count - 1] = trimmed }
            }
            if trimmed.hasPrefix("#endif") { _ = gate.popLast() }
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("#") { continue }
            if line.range(of: #"[@#]available\(macOS (2[6-9]|[3-9][0-9])"#, options: .regularExpression) != nil {
                if !available { availableDepth = depth }
                available = true
            }
            let code = line.components(separatedBy: "//").first ?? line
            let used = symbols.filter { symbol in
                code.range(of: "\\b\(symbol)\\b", options: .regularExpression) != nil
            }
            if !used.isEmpty, !code.contains("\"") {
                scan.uses += 1
                let where_ = "\(name):\(number + 1): \(trimmed)"
                if !gate.contains("#if canImport(FoundationModels)") {
                    scan.offences.append("\(where_) (not inside #if canImport(FoundationModels))")
                }
                if !isImport(trimmed), !available {
                    scan.offences.append("\(where_) (no macOS 26 availability check)")
                }
            }
            depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
            if available, depth <= availableDepth, line.contains("}") { available = false; availableDepth = .max }
        }
    }

    public static func isImport(_ trimmed: String) -> Bool {
        trimmed.range(of: #"^(@[A-Za-z_][A-Za-z0-9_]*\s+)*import\s"#, options: .regularExpression) != nil
    }
}
