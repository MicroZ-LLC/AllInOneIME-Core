import Foundation

public struct HostCallRecording: Sendable {
    public static let version = 1
    public static let format = "host-calls"

    public let keepsText: Bool

    public init(keepsText: Bool) {
        self.keepsText = keepsText
    }

    public enum Field: Equatable, Sendable {
        case text(String?)
        case range(location: Int, length: Int)
        case int(Int)
        case bool(Bool)
        case name(String)
        case rect(x: Double, y: Double, width: Double, height: Double)
        case point(x: Double, y: Double)
        case none
    }

    public func header() -> String {
        Self.encode(["recording": Self.format, "v": Self.version, "text": keepsText])
    }

    public func call(_ name: String, at time: TimeInterval, _ fields: [String: Field] = [:]) -> String {
        line(kind: "call", name: name, time: time, fields)
    }

    public func event(_ name: String, at time: TimeInterval, _ fields: [String: Field] = [:]) -> String {
        line(kind: "event", name: name, time: time, fields)
    }

    public func key(_ key: KeyEvent) -> [String: Field] {
        let modifiers = Self.modifierNames(key.modifiers)
        var fields: [String: Field] = ["mods": .name(modifiers.joined(separator: "+"))]
        if key.isRepeat { fields["repeat"] = .bool(true) }
        let shortcut = !key.modifiers.isDisjoint(with: [.command, .control])
        let typesText =
            key.key == .character && !shortcut
            && (key.isDeadKey || key.characters.unicodeScalars.allSatisfy(KeyEvent.isPrintable))
        if typesText {
            fields["key"] = .name("text")
            fields["chars"] = .text(key.characters)
            if keepsText { fields["code"] = .int(Int(key.keyCode)) }
        } else {
            fields["key"] = .name(key.key.name)
            fields["code"] = .int(Int(key.keyCode))
            if shortcut, key.key == .character {
                let chars = key.charactersIgnoringModifiers
                let plain = chars.unicodeScalars.count == 1 && chars.unicodeScalars.allSatisfy(\.isASCII)
                fields["chars"] = plain ? .name(chars) : .text(chars)
            }
        }
        return fields
    }

    public static func modifierNames(_ modifiers: Modifiers) -> [String] {
        let names: [(Modifiers, String)] = [
            (.shift, "shift"), (.control, "control"), (.option, "option"), (.command, "command"),
            (.capsLock, "capsLock"), (.function, "function"),
        ]
        return names.filter { modifiers.contains($0.0) }.map(\.1)
    }

    private func line(kind: String, name: String, time: TimeInterval, _ fields: [String: Field]) -> String {
        let milliseconds = max(time, 0) * 1000
        var object: [String: Any] = [kind: name, "t": milliseconds.isFinite ? milliseconds.rounded() / 1000 : 0]
        for (key, field) in fields { object[key] = value(field) }
        return Self.encode(object)
    }

    private func value(_ field: Field) -> Any {
        switch field {
        case let .text(text?):
            return keepsText ? text as Any : ["len": text.utf16.count]
        case .text(nil), .none:
            return NSNull()
        case let .range(location, length):
            let told = location >= 0 && location < Int(Int32.max) && length >= 0 && length < Int(Int32.max)
            return told ? [location, length] : NSNull()
        case let .int(number): return number
        case let .bool(flag): return flag
        case let .name(name): return name
        case let .rect(x, y, width, height):
            return [x, y, width, height].allSatisfy(\.isFinite) ? [x, y, width, height] : NSNull()
        case let .point(x, y): return x.isFinite && y.isFinite ? [x, y] : NSNull()
        }
    }

    private static func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }

    public indirect enum Value: Equatable, Sendable {
        case null, bool(Bool), number(Double), string(String), array([Value]), object([String: Value])

        init(_ any: Any) {
            switch any {
            case let flag as Bool where type(of: any) == Bool.self || String(describing: type(of: any)).hasSuffix("Boolean"):
                self = .bool(flag)
            case let number as NSNumber: self = .number(number.doubleValue)
            case let text as String: self = .string(text)
            case let list as [Any]: self = .array(list.map(Value.init))
            case let object as [String: Any]: self = .object(object.mapValues(Value.init))
            default: self = .null
            }
        }
    }

    public struct Line: Equatable, Sendable {
        public enum Kind: String, Sendable { case header, call, event }

        public var kind: Kind
        public var name: String
        public var time: TimeInterval?
        public var fields: [String: Value]

        public func range(_ key: String) -> Range<Int>? {
            guard case let .array(pair)? = fields[key], pair.count == 2, case let .number(location) = pair[0],
                case let .number(length) = pair[1]
            else { return nil }
            guard let start = Int(exactly: location), let count = Int(exactly: length), start >= 0, count >= 0 else { return nil }
            let (end, overflow) = start.addingReportingOverflow(count)
            return overflow ? nil : start..<end
        }

        public func length(_ key: String) -> Int? {
            switch fields[key] {
            case let .string(text)?: text.utf16.count
            case let .object(object)?:
                object["len"].flatMap {
                    if case let .number(length) = $0, let count = Int(exactly: length), count >= 0 { count } else { nil }
                }
            default: nil
            }
        }

        public func string(_ key: String) -> String? {
            if case let .string(text)? = fields[key] { text } else { nil }
        }

        public func number(_ key: String) -> Double? {
            if case let .number(number)? = fields[key] { number } else { nil }
        }
    }

    public static func parse(_ text: String) -> Line? {
        guard let data = text.data(using: .utf8), let object = try? OutsideJSON.object(with: data) as? [String: Any]
        else { return nil }
        var fields = object.mapValues(Value.init)
        let time = fields.removeValue(forKey: "t").flatMap { if case let .number(seconds) = $0 { seconds } else { nil } }
        for kind in [Line.Kind.call, .event] {
            if case let .string(name)? = fields.removeValue(forKey: kind.rawValue) {
                return Line(kind: kind, name: name, time: time, fields: fields)
            }
        }
        guard case let .string(format)? = fields.removeValue(forKey: "recording") else { return nil }
        return Line(kind: .header, name: format, time: time, fields: fields)
    }
}
