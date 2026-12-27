import Foundation

extension Autocomplete {
    static func needsSpace(_ line: String, before: String) -> Bool {
        guard let last = before.last, let next = line.first, next.isASCII && (next.isLetter || next.isNumber) || next.isCurrencySymbol
        else { return false }
        let start = String(line.prefix { $0.isASCII && $0.isLetter })
        if last.isASCII, last.isLetter { return needsSpace(betweenWords: line, start: start, before: before) }
        let run = lastRun(of: before), afterDigit = before.dropLast().last?.isNumber == true
        switch last {
        case ",", ";": return !(afterDigit && next.isNumber)
        case ":": return !(afterDigit && next.isNumber) && !(isAnAddress(run) && next.isNumber)
        case "?": return !(isAnAddress(run) && line.prefix { $0 != " " }.contains("="))
        case "!", "…": return true
        case ".":
            if afterDigit && next.isNumber { return false }
            return next.isUppercase || next.isNumber || next.isCurrencySymbol || endsWithAbbreviation(before.dropLast())
                || endsWithLetters(before.dropLast()) || before.hasSuffix("...")
        case "%", ")", "]", "”", "\"":
            guard next.isLetter, !run.contains("/"), !run.contains("=") else { return false }
            return last != "\"" || caretLine(before).filter { $0 == last }.count % 2 == 0
        default:
            return last.isNumber && isWord(start.lowercased()) && !unitsAfterNumbers.contains(start.lowercased())
        }
    }

    private static func needsSpace(betweenWords line: String, start: String, before: String) -> Bool {
        if endsWithContraction(before) { return true }
        let typed = lastWord(before), (end, next) = (typed.lowercased(), start.lowercased())
        guard !start.isEmpty else {
            var said = line.prefix { $0 != " " }
            while said.last.map({ ".,;:!?…)\"'”’".contains($0) }) == true { said.removeLast() }
            let run = lastRun(of: before)
            let goesOn =
                run.contains { "/@_\\=".contains($0) } || run.dropLast(typed.count).contains(".")
                || said.contains(where: \.isNumber) && said.contains(where: \.isLetter) && said.contains { ".@".contains($0) }
                || RedactionWords.tech.contains(end + said.lowercased().prefix { $0.isLetter || $0.isNumber })
            return !goesOn && (end.count > 1 && isWord(end) || abbreviations.contains(end))
        }
        if isAName(typed, before: before, next: start) { return true }
        if everydayWords.contains(end), everydayWords.contains(next) || end == "a" && next.count > 1 && isWord(next) {
            return !compounds.contains(end + next)
        }
        return !isWord(end + next) && isWord(end)
    }

    private static func lastRun(of text: String) -> Substring {
        text[(text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex)...]
    }

    private static func isAnAddress(_ run: Substring) -> Bool {
        run.contains("://") || run.hasPrefix("www.") || run.hasPrefix("localhost") || run.contains("/") && run.contains(".")
    }

    private static func endsWithLetters(_ text: Substring) -> Bool {
        let letters = String(text.reversed().prefix { $0.isLetter || $0 == "." }.reversed()).split(
            separator: ".", omittingEmptySubsequences: false)
        return letters.count > 1 && letters.allSatisfy { $0.count == 1 }
    }

    private static func isAName(_ typed: String, before: String, next: String) -> Bool {
        guard !typed.isEmpty, typed != "I", typed.allSatisfy(\.isUppercase), next.first?.isLowercase == true, isWord(next.lowercased())
        else { return false }
        return typed.count > 1 || before.dropLast(typed.count + 1).last?.isLetter == true
    }

    static func droppingUnfinishedWord(_ line: String, before: String) -> String {
        let word = lastWord(before), typed = word.lowercased(), said = line.lowercased()
        guard !typed.isEmpty, !isWord(typed), !endsWithContraction(before) else { return line }
        if said.hasPrefix(typed) {
            let isBegun = line.hasPrefix(word) || word.allSatisfy(\.isLowercase) || word.count > 2 && !word.allSatisfy(\.isUppercase)
            return isBegun ? String(line.dropFirst(typed.count)) : line
        }
        let next = String(said.prefix { $0.isASCII && $0.isLetter })
        guard !next.isEmpty, !isWord(typed + next) else { return line }
        let overlap = (1..<typed.count).reversed().first { count in
            next.count > count && next.hasPrefix(typed.suffix(count)) && isWord(String(typed.dropLast(count)) + next)
        }
        return overlap.map { String(line.dropFirst($0)) } ?? line
    }

    static func gluesAWordOn(_ line: String, before: String, after: String = "") -> Bool {
        let typed = lastWord(before), next = String(line.prefix { $0.isASCII && $0.isLetter })
        guard let last = typed.last, let first = next.first else { return false }
        let (end, start) = (typed.lowercased(), next.lowercased())
        if isWord(end + start) || isWord(end) || endsWithContraction(before) || isAName(typed, before: before, next: next) { return false }
        if last.isLowercase && first.isUppercase { return true }
        if isWord(start) { return true }
        let field = before.dropLast(typed.count) + " " + after
        return field.split { !($0.isASCII && $0.isLetter) }.contains { $0.lowercased() == start }
    }

    static func endsWithContraction(_ text: String) -> Bool {
        let end = lastWord(text)
        let rest = text.dropLast(end.count)
        guard ["s", "t", "d", "m", "ll", "re", "ve"].contains(end.lowercased()), let mark = rest.last, mark == "'" || mark == "’"
        else { return false }
        return rest.dropLast().last?.isLetter == true
    }

    static func isWord(_ word: String) -> Bool {
        everydayWords.contains(word) || moreWords.contains(word) || RedactionWords.isEnglish(word)
    }

    static let unitsAfterNumbers: Set<String> = ["a", "am"]

    static let everydayWords: Set<String> = Set(
        ("a i am an and any are as at be been before but by can come could did do does down for from get go going good got had has have he "
            + "her here him his how if in is it its just know late let like look make many may me men more much my need new next no not now of "
            + "off oh ok hi on one or our out over see send she should so some still take tell than that the their them then there these they "
            + "think this time to today too try two up us very want was way we well were what when where which while who why will with work "
            + "would yes you your back after all about again also always because each every ever early first last left long old only other "
            + "same soon such ten test read talk call pay day days week year end start stop help home set put pick sign log check follow turn "
            + "find break hang clean wake give show hold bring run move stand use able around away case far").split(separator: " ").map(
                String.init))

    static let compounds: Set<String> = [
        "aboard", "about", "abroad", "across", "again", "ago", "ahead", "alone", "around", "asleep", "await", "award", "aware", "another",
        "anyhow", "anyone", "anyway", "anywhere", "asset", "become", "behave", "belong", "cannot", "door", "everyone", "everywhere",
        "forever", "forget", "forgive", "forgot", "gotten", "however", "income", "input", "intake", "into", "maybe", "noon", "nowhere",
        "often", "outcome", "outlook", "output", "overall",
        "overcome", "overlook", "some", "somehow", "someone", "someway", "somewhat", "somewhere", "theme", "today", "upset", "weekday",
        "weekend",
        "whatever", "whenever", "whereas", "wherever", "whichever", "whoever", "withhold", "within", "without", "workday",
    ]

    static let moreWords: Set<String> = Set(
        ("became began box boxes clipboard demo dialog download downloaded downloads earlier euro euros facebook feet gmail google heard held "
            + "inbox instagram internet iphone laptop laptops mom netflix newest offline okay oldest paid screenshot screenshots shortcut "
            + "shortcuts slack timeline using wechat whatsapp women workflow youtube").split(separator: " ").map(String.init))
}
