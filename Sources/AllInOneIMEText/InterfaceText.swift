import Foundation

public struct UIString: ExpressibleByStringInterpolation, Equatable, Sendable {
    public var format: String
    public var arguments: [String]

    public init(_ string: String) {
        format = Self.escaped(string)
        arguments = []
    }

    static func escaped(_ literal: String) -> String {
        literal.utf8.contains(UInt8(ascii: "%")) ? literal.replacingOccurrences(of: "%", with: "%%") : literal
    }

    public init(stringLiteral value: String) { self.init(value) }

    public init(stringInterpolation: Interpolation) {
        format = stringInterpolation.format
        arguments = stringInterpolation.arguments
    }

    public var text: String { InterfaceText.fill(format, arguments) ?? format }

    public static func + (lhs: UIString, rhs: UIString) -> UIString {
        var joined = lhs
        joined.format += rhs.format
        joined.arguments += rhs.arguments
        return joined
    }

    public struct Interpolation: StringInterpolationProtocol {
        var format = ""
        var arguments: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {
            format.reserveCapacity(literalCapacity + 2 * interpolationCount)
        }

        public mutating func appendLiteral(_ literal: String) { format += UIString.escaped(literal) }

        public mutating func appendInterpolation<T>(_ value: T) {
            format += "%@"
            arguments.append("\(value)")
        }
    }
}

public enum InterfaceText {
    public typealias Lookup = @Sendable (_ key: String, _ language: String) -> String?

    public static var lookup: Lookup {
        get { current.withLock { $0 }?.lookup ?? { _, _ in nil } }
        set { current.withLock { $0 = Installed(lookup: newValue) } }
    }

    public static var lookupInstalled: Bool { current.withLock { $0 != nil } }

    private struct Installed { let lookup: Lookup }

    private static let current = Locked<Installed?>(initialState: nil)

    public static func translate(_ english: UIString, in bundle: Bundle) -> String? {
        translate(english, key: english.format, in: bundle)
    }

    public static func translate(_ english: UIString, key: String, in bundle: Bundle) -> String? {
        format(key, in: bundle).flatMap { fill($0, english.arguments) }
    }

    public static func translate(_ english: UIString, in table: [String: String]) -> String? {
        translate(english, key: english.format, in: table)
    }

    public static func translate(_ english: UIString, key: String, in table: [String: String]) -> String? {
        table[key].flatMap { fill($0, english.arguments) }
    }

    public static func text(_ chinese: UIString, _ english: UIString, key: String? = nil, language: String) -> String {
        chosen(chinese, english, language: language) {
            lookup(key ?? english.format, language).flatMap { fill($0, english.arguments) }
        }
    }

    public static func text(_ chinese: UIString, _ english: UIString, key: String? = nil, language: String,
                            lookup: Lookup) -> String {
        chosen(chinese, english, language: language) {
            lookup(key ?? english.format, language).flatMap { fill($0, english.arguments) }
        }
    }

    public static func text(_ chinese: UIString, _ english: UIString, key: String? = nil, language: String,
                            app: Bundle) -> String {
        chosen(chinese, english, language: language) {
            bundle(language, app: app).flatMap { translate(english, key: key ?? english.format, in: $0) }
        }
    }

    private static func chosen(_ chinese: UIString, _ english: UIString, language: String, translated: () -> String?) -> String {
        switch language {
        case "zh-Hans": return chinese.text
        case "en": return english.text
        default: return translated() ?? english.text
        }
    }

    public static func bundle(_ language: String, app: Bundle) -> Bundle? {
        app.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
    }

    public static func bundleLookup(app: Bundle) -> Lookup {
        let bundles = Locked<(app: Bundle, found: [String: Bundle?])>(initialState: (app, [:]))
        return { key, language in
            let lproj = bundles.withLock { state -> Bundle? in
                if let found = state.found[language] { return found }
                let found = bundle(language, app: state.app)
                state.found[language] = found
                return found
            }
            return lproj.flatMap { format(key, in: $0) }
        }
    }

    public static func tableLookup(_ tables: [String: [String: String]]) -> Lookup {
        { key, language in tables[language]?[key] }
    }

    static func format(_ key: String, in bundle: Bundle) -> String? {
        let missing = "\u{1}"
        let translation = bundle.localizedString(forKey: key, value: missing, table: "Localizable")
        return translation == missing ? nil : translation
    }

    public static func fill(_ format: String, _ arguments: [String]) -> String? {
        guard format.utf8.contains(UInt8(ascii: "%")), format.contains("%") else { return format }
        var text = ""
        var sequential = 0
        var scalars = format.unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            guard scalar == "%" else {
                text.unicodeScalars.append(scalar)
                continue
            }
            var digits = ""
            var next = scalars.next()
            while let digit = next, ("0"..."9").contains(digit) {
                digits.unicodeScalars.append(digit)
                next = scalars.next()
            }
            let index: Int
            switch (digits.isEmpty, next) {
            case (true, "%"?):
                text += "%"
                continue
            case (true, "@"?):
                index = sequential
                sequential += 1
            case (false, "$"?):
                guard let position = Int(digits), position > 0, scalars.next() == "@" else { return nil }
                index = position - 1
            default: return nil
            }
            guard index < arguments.count else { return nil }
            text += arguments[index]
        }
        return text
    }
}

public struct InterfaceWords: Sendable {
    public var language: String

    public init(language: String) { self.language = language }

    public init(chinese: Bool) { language = InterfaceLanguage.code(chinese: chinese) }

    public var chinese: Bool { InterfaceLanguage.isChinese(language) }

    public func tr(_ chinese: UIString, _ english: UIString, key: String? = nil) -> String {
        InterfaceText.text(chinese, english, key: key, language: language)
    }

    public func chineseOnly(_ text: String) -> String {
        guard !InterfaceLanguage.isSimplifiedChinese(language) else { return text }
        return text.applyingTransform(StringTransform(rawValue: "Hans-Hant"), reverse: false) ?? text
    }
}

public final class Locked<State>: @unchecked Sendable {
    private let lock = NSLock()
    private var state: State

    public init(initialState: State) {
        state = initialState
    }

    public func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try body(&state)
    }

    public func withLockIfFree<R>(_ body: (inout State) throws -> R) rethrows -> R? {
        guard lock.try() else { return nil }
        defer { lock.unlock() }
        return try body(&state)
    }
}
