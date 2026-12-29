import Foundation

extension InlineAnswer {
    static let unit = Finder(kind: .unit) { line, setting in
        units.compactMap { unit in
            guard let typed = measured(unit, line), typed.value > 0 || unit.isTemperature, isWhole(typed, line) else { return nil }
            return Match(length: typed.length, mayBeUnfinished: typed.mayBeUnfinished) { wording in
                guard !unit.isMetric || wording == .english && usCustomaryRegions.contains(setting.region.uppercased()) else { return nil }
                let value = threeDigits(unit.converted(typed.value))
                return wording.written(value + (unit.isTemperature ? "" : " ") + unit.target[wording])
            }
        }
    }

    private struct Measured {
        var value: Double
        var length: Int
        var mayBeUnfinished: Bool
    }

    private static func measured(_ unit: Unit, _ typed: InlineAnswerLine) -> Measured? {
        let ways = [
            (unit.names, false, false), (unit.spacedNames, false, true), (unit.symbols, true, false), (unit.spacedSymbols, true, true),
        ]
        for (names, exactly, needsSpace) in ways {
            var line = typed
            guard let name = line.take(longestOf: names, exactly: exactly), line.skipSpaces() || !needsSpace,
                let value = takeAmount(&line, unit)
            else { continue }
            return Measured(value: value, length: line.length, mayBeUnfinished: name.count <= 2 && name.allSatisfy(\.isASCII))
        }
        for frame in unit.frames {
            var line = typed
            guard line.take(longestOf: [frame.after]) != nil else { continue }
            line.skipSpaces()
            guard let value = takeAmount(&line, unit) else { continue }
            line.skipSpaces()
            guard line.take(longestOf: [frame.before]) != nil else { continue }
            return Measured(value: value, length: line.length, mayBeUnfinished: false)
        }
        return nil
    }

    private static let signsInWords = ["零下", "负", "負", "minus", "negative", "below"]
    private static let joinsMeasures = ["and", "又", "'", "′", "’"]
    private static let smallerParts = units.flatMap { $0.names + $0.spacedNames + $0.symbols }.map { $0.lowercased() }

    private static func isWhole(_ typed: Measured, _ line: InlineAnswerLine) -> Bool {
        var before = InlineAnswerLine(line.characters.dropLast(typed.length).map(String.init).joined())
        before.skipSpaces()
        var signed = before
        guard signed.take(longestOf: signsInWords) == nil else { return false }
        if before.take(longestOf: joinsMeasures) != nil { before.skipSpaces() }
        if before.takeNumber() != nil { return false }
        guard before.take(longestOf: smallerParts) != nil else { return true }
        before.skipSpaces()
        return before.takeNumber() == nil
    }

    private static func takeAmount(_ line: inout InlineAnswerLine, _ unit: Unit) -> Double? {
        let start = line
        if let value = line.takeNumber() { return value }
        guard unit.isTemperature else { return nil }
        line = start
        guard let value = line.takeNegativeNumber() else { return nil }
        return value
    }

    static func threeDigits(_ value: Double) -> String {
        let toTenths = (value * 10).rounded() / 10
        if abs(value) >= 1, abs(value) < 100, toTenths == toTenths.rounded() { return String(Int(toTenths)) }
        guard value != 0 else { return "0" }
        let places = 2 - Int(floor(log10(abs(value))))
        let scale = pow(10, Double(abs(places)))
        let rounded = places >= 0 ? (value * scale).rounded() / scale : (value / scale).rounded() * scale
        return Arithmetic.format(rounded == 0 ? 0 : rounded)
    }
}

extension InlineAnswerLine {
    mutating func takeNegativeNumber() -> Double? {
        let digits = characters[..<end].reversed().prefix { $0.isASCII && $0.isNumber || $0 == "." }.count
        var signed = InlineAnswerLine(characters[(end - digits)..<end].map(String.init).joined())
        guard let value = signed.takeNumber() else { return nil }
        var line = self
        for _ in 0..<digits { _ = line.last.map { line.take($0) } }
        guard line.take("-") || line.take("−"), line.startsWord, line.last != "." else { return nil }
        self = line
        return -value
    }
}
