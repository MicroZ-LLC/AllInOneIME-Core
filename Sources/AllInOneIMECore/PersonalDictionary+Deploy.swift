import Foundation

extension PersonalDictionaryStore {

    static func compiledSources(_ userDirectory: URL) -> [(source: URL, compiled: URL, marker: String)] {
        let build = userDirectory.appendingPathComponent("build", isDirectory: true)
        let schemas = [PinyinScheme.fullSchema] + PinyinScheme.others.map(\.schema)
        return [
            (
                userDirectory.appendingPathComponent("default.custom.yaml"), build.appendingPathComponent("default.yaml"),
                PinyinScheme.schemaListMarker
            )
        ]
            + schemas.map {
                (
                    userDirectory.appendingPathComponent("\($0).custom.yaml"), build.appendingPathComponent("\($0).schema.yaml"),
                    FuzzyPinyin.marker
                )
            }
    }

    public static func datePatches(userDirectory: URL, since: Date?, all: Bool = false) throws {
        let fm = FileManager.default
        for (source, compiled, marker) in compiledSources(userDirectory) {
            guard let attributes = try? fm.attributesOfItem(atPath: source.path),
                attributes[.type] as? FileAttributeType == .typeRegular, let written = attributes[.modificationDate] as? Date,
                let built = try? fm.attributesOfItem(atPath: compiled.path),
                built[.type] as? FileAttributeType == .typeRegular, let builtAt = built[.modificationDate] as? Date,
                let recorded = recordedTime(of: source.deletingPathExtension().lastPathComponent, in: compiled),
                let handle = try? FileHandle(forReadingFrom: source)
            else { continue }
            let head = (try? handle.read(upToCount: marker.utf8.count + 1)) ?? Data()
            try? handle.close()
            guard head == Data((marker + "\n").utf8) else { continue }
            let second = written.timeIntervalSince1970.rounded(.down)
            guard second == Double(recorded), all || written > min(builtAt, since ?? builtAt) else { continue }
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: second + 1.5)], ofItemAtPath: source.path)
        }
    }

    static func recordedTime(of id: String, in compiled: URL) -> Int? {
        guard let handle = try? FileHandle(forReadingFrom: compiled) else { return nil }
        defer { try? handle.close() }
        let head = String(decoding: (try? handle.read(upToCount: 16 * 1024)) ?? Data(), as: UTF8.self)
        var section = ""
        for line in head.split(whereSeparator: \.isNewline) {
            let indent = line.prefix(while: { $0 == " " }).count
            let content = line.trimmingCharacters(in: .whitespaces)
            switch indent {
            case 0: guard content == "__build_info:" else { return nil }
            case 2: section = content
            default:
                guard section == "timestamps:", let colon = content.lastIndex(of: ":") else { continue }
                let key = content[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                if key == id { return Int(content[content.index(after: colon)...].trimmingCharacters(in: .whitespaces)) }
            }
        }
        return nil
    }

    static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 128 && name != "." && name != ".."
            && name.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0)
            }
    }

    static func isToken(_ value: String) -> Bool {
        value.hasPrefix("dict_") && value.utf8.count == 41
            && value.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    func removeBuiltDictionary() {
        let build = userDirectory.appendingPathComponent("build", isDirectory: true)
        for kind in ["table", "prism", "reverse"] {
            let built = build.appendingPathComponent("\(Self.dictionaryName).\(kind).bin")
            guard (try? checkRegular(built)) != nil else { continue }
            try? FileManager.default.removeItem(at: built)
        }
    }
}
