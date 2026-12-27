import Foundation
import AllInOneIMEScriptEngine
internal import CQuickJS

final class QuickJSValue: ScriptValue {
    let runtime: QuickJSRuntime
    let value: JSValue

    init(_ runtime: QuickJSRuntime, _ value: JSValue) {
        self.runtime = runtime
        self.value = value
    }

    deinit { JS_FreeValueRT(runtime.rt, value) }

    var isUndefined: Bool { JS_IsUndefined(value) }
    var isObject: Bool { JS_IsObject(value) }
    var isString: Bool { JS_IsString(value) }
    var isNumber: Bool { JS_IsNumber(value) }
    var boolValue: Bool { JS_ToBool(runtime.ctx, value) == 1 }

    var numberValue: Double? {
        guard isNumber else { return nil }
        var number = 0.0
        JS_ToFloat64(runtime.ctx, &number, value)
        return number
    }

    func toString() -> String? {
        runtime.enter {
            let text = runtime.string(value)
            if text == nil { runtime.takeException() }
            return text
        }
    }

    func toArray() -> [Any]? {
        runtime.enter {
            if JS_IsObject(value) {
                var ancestors = [value]
                var budget = QuickJSRuntime.maxNodes
                return runtime.items(of: value, ancestors: &ancestors, budget: &budget)
            }
            if !JS_IsNull(value) && !JS_IsUndefined(value) { runtime.throwError(.type, "Cannot convert primitive to NSArray") }
            return nil
        }
    }

    func toDictionary() -> [String: Any]? {
        runtime.enter {
            if JS_IsObject(value) {
                var ancestors = [value]
                var budget = QuickJSRuntime.maxNodes
                return runtime.properties(of: value, ancestors: &ancestors, budget: &budget)
            }
            if !JS_IsNull(value) && !JS_IsUndefined(value) { runtime.throwError(.type, "Cannot convert primitive to NSDictionary") }
            return nil
        }
    }

    func property(_ name: String) -> (any ScriptValue)? {
        runtime.enter { runtime.wrap(JS_GetPropertyStr(runtime.ctx, value, name)) }
    }

    func call(_ arguments: [Any]) -> (any ScriptValue)? {
        runtime.run {
            var values = arguments.map { runtime.makeValue($0) }
            defer { values.forEach { JS_FreeValue(runtime.ctx, $0) } }
            return JS_Call(runtime.ctx, value, QJS_Undefined(), Int32(values.count), &values)
        }
    }
}

extension QuickJSRuntime {
    static let maxDepth = 256
    static let maxItems = 1 << 20
    static let maxNodes = 65_536
    static let field = Int32(JS_PROP_CONFIGURABLE | JS_PROP_WRITABLE | JS_PROP_ENUMERABLE)

    func makeValue(_ value: Any?, depth: Int = 0) -> JSValue {
        guard let value else { return QJS_Undefined() }
        if let value = value as? QuickJSValue {
            if value.runtime === self { return JS_DupValue(ctx, value.value) }
            return makeValue(value.runtime.enter { value.runtime.object(of: value.value) }, depth: depth)
        }
        guard depth < Self.maxDepth, ThreadStack.here() > stackFloor else { return QJS_Undefined() }
        switch value {
        case let text as String:
            return newString(text)
        case let text as Substring:
            return newString(String(text))
        case let number as NSNumber where type(of: value) is NSNumber.Type:
            if number.isBoolean { return JS_NewBool(ctx, number.boolValue) }
            return JS_NewFloat64(ctx, number.doubleValue)
        case let flag as Bool:
            return JS_NewBool(ctx, flag)
        case let integer as any BinaryInteger:
            if let exact = Int64(exactly: integer) { return JS_NewInt64(ctx, exact) }
            return JS_NewFloat64(ctx, Double(integer))
        case let number as any BinaryFloatingPoint:
            return JS_NewFloat64(ctx, Double(number))
        case let items as [Any]:
            let array = JS_NewArray(ctx)
            guard !JS_IsException(array) else { return failed() }
            for (index, item) in items.enumerated() {
                JS_DefinePropertyValueUint32(ctx, array, UInt32(index), makeValue(item, depth: depth + 1), Self.field)
            }
            return array
        case let fields as [String: Any]:
            return makeObject(fields.map { ($0.key, $0.value) }, depth: depth)
        case let fields as [AnyHashable: Any]:
            return makeObject(fields.map { ("\($0.key.base)", $0.value) }, depth: depth)
        case is NSNull:
            return QJS_Null()
        case let date as Date:
            let made = JS_NewDate(ctx, date.timeIntervalSince1970 * 1000)
            return JS_IsException(made) ? failed() : made
        default:
            let mirror = Mirror(reflecting: value)
            guard mirror.displayStyle == .optional else { return QJS_Undefined() }
            return mirror.children.first.map { makeValue($0.value, depth: depth) } ?? QJS_Null()
        }
    }

    private func makeObject(_ fields: [(String, Any)], depth: Int) -> JSValue {
        let object = JS_NewObject(ctx)
        guard !JS_IsException(object) else { return failed() }
        for (name, item) in fields {
            JS_DefinePropertyValueStr(ctx, object, name, makeValue(item, depth: depth + 1), Self.field)
        }
        return object
    }

    private func newString(_ text: String) -> JSValue {
        var text = text
        let made = text.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) { JS_NewStringLen(ctx, $0.baseAddress, $0.count) }
        }
        return JS_IsException(made) ? failed() : made
    }

    private func failed() -> JSValue {
        takeException()
        return QJS_Undefined()
    }

    enum ErrorKind {
        case type, `internal`
    }

    func throwError(_ kind: ErrorKind, _ message: String) {
        switch kind {
        case .type: _ = QJS_ThrowTypeError(ctx, message)
        case .internal: _ = QJS_ThrowInternalError(ctx, message)
        }
        takeException()
    }
}

extension QuickJSRuntime {
    func object(of value: JSValue) -> Any? {
        var ancestors: [JSValue] = []
        var budget = Self.maxNodes
        return object(of: value, ancestors: &ancestors, budget: &budget)
    }

    private func object(of value: JSValue, ancestors: inout [JSValue], budget: inout Int) -> Any? {
        guard budget > 0, !clock.isUp else { return nil }
        budget -= 1
        if JS_IsBool(value) { return NSNumber(value: JS_ToBool(ctx, value) == 1) }
        if JS_IsNumber(value) {
            var number = 0.0
            JS_ToFloat64(ctx, &number, value)
            return Self.number(number)
        }
        if JS_IsString(value) { return string(value) }
        if JS_IsNull(value) { return NSNull() }
        guard JS_IsObject(value) else { return nil }
        if JS_IsDate(value) {
            var time = Double.nan
            let got = JS_Call(ctx, dateTime, value, 0, nil)
            if JS_IsException(got) || JS_ToFloat64(ctx, &time, got) < 0 { dropException() }
            JS_FreeValue(ctx, got)
            return Date(timeIntervalSince1970: time / 1000)
        }
        let array = JS_IsArray(value)
        guard ancestors.count < Self.maxDepth, ThreadStack.here() > stackFloor,
            !ancestors.contains(where: { JS_IsStrictEqual(ctx, $0, value) })
        else {
            return array ? [Any]() : [String: Any]() as Any
        }
        ancestors.append(value)
        defer { ancestors.removeLast() }
        return array
            ? items(of: value, ancestors: &ancestors, budget: &budget)
            : properties(of: value, ancestors: &ancestors, budget: &budget)
    }

    func items(of value: JSValue, ancestors: inout [JSValue], budget: inout Int) -> [Any] {
        var count: UInt32 = 0
        let length = JS_GetPropertyStr(ctx, value, "length")
        if JS_IsException(length) || JS_ToUint32(ctx, &count, length) < 0 { dropException() }
        JS_FreeValue(ctx, length)
        var items: [Any] = []
        for index in 0..<min(Int(count), Self.maxItems) {
            guard budget > 0, !clock.isUp else { break }
            let item = JS_GetPropertyUint32(ctx, value, UInt32(index))
            if JS_IsException(item) { dropException() }
            items.append(object(of: item, ancestors: &ancestors, budget: &budget) ?? NSNull())
            JS_FreeValue(ctx, item)
        }
        return items
    }

    func properties(of value: JSValue, ancestors: inout [JSValue], budget: inout Int) -> [String: Any] {
        var names: [(String, JSAtom)] = []
        var seen = Set<String>()
        var prototypes: [JSValue] = []
        defer { for proto in prototypes { JS_FreeValue(ctx, proto) } }
        var holder = JS_DupValue(ctx, value)
        while JS_IsObject(holder), prototypes.count < Self.maxDepth, budget > 0, !clock.isUp {
            if prototypes.contains(where: { JS_IsStrictEqual(ctx, $0, holder) }) { break }
            prototypes.append(JS_DupValue(ctx, holder))
            var table: UnsafeMutablePointer<JSPropertyEnum>?
            var count: UInt32 = 0
            guard JS_GetOwnPropertyNames(ctx, &table, &count, holder, Int32(JS_GPN_STRING_MASK | JS_GPN_SET_ENUM)) == 0 else {
                dropException()
                break
            }
            for index in 0..<Int(count) {
                guard budget > 0, !clock.isUp else { break }
                guard let entry = table?[index], let name = atomName(entry.atom), seen.insert(name).inserted,
                    entry.is_enumerable
                else { continue }
                names.append((name, JS_DupAtom(ctx, entry.atom)))
            }
            JS_FreePropertyEnum(ctx, table, count)
            let prototype = JS_GetPrototype(ctx, holder)
            if JS_IsException(prototype) { dropException() }
            JS_FreeValue(ctx, holder)
            holder = prototype
        }
        JS_FreeValue(ctx, holder)
        var fields: [String: Any] = [:]
        for (name, atom) in names {
            defer { JS_FreeAtom(ctx, atom) }
            guard budget > 0, !clock.isUp else { continue }
            let field = JS_GetProperty(ctx, value, atom)
            if JS_IsException(field) { dropException() }
            if let converted = object(of: field, ancestors: &ancestors, budget: &budget) { fields[name] = converted }
            JS_FreeValue(ctx, field)
        }
        return fields
    }

    private func atomName(_ atom: JSAtom) -> String? {
        let name = JS_AtomToString(ctx, atom)
        defer { JS_FreeValue(ctx, name) }
        guard !JS_IsException(name), let text = string(name) else {
            dropException()
            return nil
        }
        return text
    }

    func string(_ value: JSValue) -> String? {
        var length = 0
        guard let text = JS_ToCStringLen(ctx, &length, value) else { return nil }
        defer { JS_FreeCString(ctx, text) }
        return String(decoding: UnsafeRawBufferPointer(start: text, count: length), as: UTF8.self)
    }

    static func number(_ value: Double) -> NSNumber {
        if value.rounded() == value, abs(value) <= 9_007_199_254_740_992 { return NSNumber(value: Int64(value)) }
        return NSNumber(value: value)
    }
}

extension NSNumber {
    var isBoolean: Bool {
        self === NSNumber(value: true) || self === NSNumber(value: false)
    }
}
