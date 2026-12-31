import Foundation

enum CompletionTemplate {
    enum Part: Equatable {
        case text(String)
        case variable(String)
    }

    static func parts(_ template: String) -> [Part]? {
        var parts: [Part] = []
        var text = ""
        var index = template.startIndex
        while index < template.endIndex {
            let character = template[index]
            if character == "}" { return nil }
            guard character == "{" else {
                text.append(character)
                index = template.index(after: index)
                continue
            }
            guard let close = template[index...].firstIndex(of: "}") else { return nil }
            let name = String(template[template.index(after: index)..<close])
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
            if !text.isEmpty { parts.append(.text(text)) }
            text = ""
            parts.append(.variable(name))
            index = template.index(after: close)
        }
        if !text.isEmpty { parts.append(.text(text)) }
        return parts
    }

    static func fill(_ templates: [String], with item: CompletionItem) -> String? {
        fill(templates.compactMap(parts), with: item)
    }

    static func fill(_ templates: [[Part]], with item: CompletionItem) -> String? {
        for parts in templates {
            if let filled = fill(template: parts, with: item) { return filled }
        }
        return nil
    }

    static func fill(template parts: [Part], with item: CompletionItem) -> String? {
        var out = ""
        for part in parts {
            switch part {
            case let .text(text): out += text
            case let .variable(name):
                guard let value = value(of: name, in: item) else { return nil }
                out += value
            }
        }
        return CompletionOutput.clean(out)
    }

    static func value(of name: String, in item: CompletionItem) -> String? {
        switch name {
        case "match": return item.match
        case "arg": return item.arg ?? item.match
        default: return item.variables?[name]
        }
    }
}

enum SuggestionsToken {
    static func normalized(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { (0xFF01...0xFF5E).contains($0.value) || $0.value == 0x3000 }) else { return text }
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0xFF01...0xFF5E).contains(scalar.value), let ascii = Unicode.Scalar(scalar.value - 0xFEE0) {
                scalars.append(ascii)
            } else if scalar.value == 0x3000 {
                scalars.append(" ")
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    static func isTokenCharacter(_ character: Character) -> Bool {
        if let ascii = character.asciiValue { return isLetterOrDigit(ascii) || "._-@#".utf8.contains(ascii) }
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return (0xC0...0x24F).contains(scalar.value) && character.isLetter
    }

    static func isIdentifierCharacter(_ character: Character) -> Bool {
        if let ascii = character.asciiValue { return isLetterOrDigit(ascii) || ascii == UInt8(ascii: "_") }
        return isTokenCharacter(character)
    }

    private static func isLetterOrDigit(_ ascii: UInt8) -> Bool {
        switch ascii {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"):
            return true
        default: return false
        }
    }

    static func identifier(endingAt text: String) -> String {
        String(text.reversed().prefix { isIdentifierCharacter($0) }.reversed())
    }
}

public enum CompletionOutput {
    public enum Failure: Error, Equatable {
        case tooLarge(bytes: Int)
        case tooManyItems(Int)
        case notAList

        public var message: String {
            switch self {
            case .tooLarge:
                return tr("插件返回的列表超过 4 MB，没有用", "The plugin's list is larger than 4 MB: not used")
            case .tooManyItems:
                return tr("插件返回的列表超过 20,000 项，没有用", "The plugin's list has more than 20,000 items: not used")
            case .notAList:
                return tr("插件返回的不是带 items 列表的 JSON 对象", "The plugin didn't return a JSON object with an items list")
            }
        }

        public var programMessage: String {
            switch self {
            case .tooLarge:
                return tr("程序输出的列表超过 4 MB，没有用", "The program's list is larger than 4 MB: not used")
            case .tooManyItems:
                return tr("程序输出的列表超过 20,000 项，没有用", "The program's list has more than 20,000 items: not used")
            case .notAList:
                return tr("程序输出的 JSON 不是带 items 列表的对象", "The program printed JSON that isn't an object with an items list")
            }
        }
    }

    public static func read(_ data: Data, digitsOnly: Bool = false) -> Result<CompletionList, Failure> {
        guard data.count <= CompletionList.maxBytes else { return .failure(.tooLarge(bytes: data.count)) }
        guard let object = (try? OutsideJSON.object(with: data, options: [.fragmentsAllowed])) as? [String: Any],
            let entries = object["items"] as? [Any]
        else { return .failure(.notAList) }
        guard entries.count <= CompletionList.maxItems else { return .failure(.tooManyItems(entries.count)) }
        var items: [CompletionItem] = []
        var seen = Set<String>()
        items.reserveCapacity(entries.count)
        for entry in entries {
            guard let item = item(entry), !digitsOnly || item.match.allSatisfy({ $0.isASCII && $0.isNumber }),
                seen.insert(item.match.lowercased()).inserted
            else { continue }
            items.append(item)
        }
        let fetchedAt = (object["fetchedAt"] as? NSNumber).flatMap { number -> Double? in
            number.isBoolean ? nil : number.doubleValue
        }
        return .success(CompletionList(items: items, fetchedAt: fetchedAt))
    }

    public static func readProgram(_ data: Data) -> Result<CompletionList, Failure> {
        guard data.count <= CompletionList.maxBytes else { return .failure(.tooLarge(bytes: data.count)) }
        if data.first(where: { !" \t\r\n".utf8.contains($0) }) == UInt8(ascii: "{") {
            return read(data).map { list in
                var list = list
                for index in list.items.indices {
                    guard let title = list.items[index].title, list.items[index].variables?["title"] == nil else { continue }
                    list.items[index].variables = (list.items[index].variables ?? [:]).merging(["title": title]) { kept, _ in kept }
                }
                return list
            }
        }
        var items: [CompletionItem] = []
        var seen = Set<String>()
        var lines = 0
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
                .map { clean(String($0)).trimmingCharacters(in: .whitespaces) }
            guard !fields.allSatisfy(\.isEmpty) else { continue }
            lines += 1
            guard lines <= CompletionList.maxItems else { return .failure(.tooManyItems(lines)) }
            let match = fields[0]
            guard isMatch(match), seen.insert(match.lowercased()).inserted else { continue }
            let title = fields.count > 1 && !fields[1].isEmpty ? String(fields[1].prefix(300)) : nil
            let url = fields.count > 2 && !fields[2].isEmpty ? String(fields[2].prefix(2000)) : nil
            var variables: [String: String] = [:]
            (variables["title"], variables["url"]) = (title, url)
            items.append(CompletionItem(match: match, title: title, variables: variables.isEmpty ? nil : variables))
        }
        return .success(CompletionList(items: items))
    }

    static func item(_ entry: Any) -> CompletionItem? {
        guard let fields = entry as? [String: Any], let raw = fields["match"] as? String else { return nil }
        let match = clean(raw)
        guard isMatch(match) else { return nil }
        func text(_ key: String, limit: Int = 300) -> String? {
            guard let value = fields[key] as? String else { return nil }
            let cleaned = String(clean(value).prefix(limit))
            return cleaned.isEmpty ? nil : cleaned
        }
        var variables: [String: String]?
        if let raw = fields["variables"] as? [String: Any] {
            var kept: [String: String] = [:]
            for (name, value) in raw.prefix(32) {
                guard let value = value as? String else { continue }
                kept[name] = String(clean(value).prefix(2000))
            }
            variables = kept.isEmpty ? nil : kept
        }
        return CompletionItem(
            match: match, title: text("title"), subtitle: text("subtitle"), arg: text("arg", limit: 2000),
            variables: variables)
    }

    static func isMatch(_ text: String) -> Bool {
        (1...64).contains(text.count)
            && text.allSatisfy { character in
                "._-@#".contains(character)
                    || character.unicodeScalars.count == 1 && (character.isLetter || character.isNumber)
                        && !(character.unicodeScalars.first?.properties.isEmojiPresentation ?? false)
            }
    }

    static func clean(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: isHidden) else { return text }
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where !isHidden(scalar) { scalars.append(scalar) }
        return String(scalars)
    }

    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: return true
        default: return false
        }
    }
}
