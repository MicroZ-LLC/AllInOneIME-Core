import AllInOneIMECore
import Foundation

extension WireServer {
    static func check(_ hello: Hello) -> String? {
        if hello.client.utf16.count > FieldLimits.app || hello.capabilities.count > FieldLimits.scopes {
            return "hello over its limits"
        }
        return nil
    }

    static func check(_ field: WireField) -> String? {
        if field.app.utf16.count > FieldLimits.app { return "field.app over \(FieldLimits.app) units" }
        if field.process.utf16.count > FieldLimits.app { return "field.process over \(FieldLimits.app) units" }
        if field.layout.utf16.count > FieldLimits.app { return "field.layout over \(FieldLimits.app) units" }
        if field.scopes.count > FieldLimits.scopes { return "field.scopes over \(FieldLimits.scopes) entries" }
        return nil
    }

    func check(_ frame: KeyFrame) -> String? {
        if frame.key.text.utf16.count > FieldLimits.keyText { return "key.text over \(FieldLimits.keyText) units" }
        if (frame.key.textIgnoringModifiers?.utf16.count ?? 0) > FieldLimits.keyText {
            return "key.textIgnoringModifiers over \(FieldLimits.keyText) units"
        }
        return frame.ctx.flatMap(check)
    }

    func check(_ ctx: WireContext) -> String? { check(ctx, read: false) }

    func check(_ ctx: WireContext, read: Bool) -> String? {
        let before = read ? max(configuration.limits.readBefore, FieldLimits.before) : FieldLimits.before
        if ctx.before.utf16.count > before { return "ctx.before over \(before) units" }
        if let after = ctx.after, after.utf16.count > FieldLimits.after { return "ctx.after over \(FieldLimits.after) units" }
        if ctx.selText.utf16.count > configuration.limits.selection {
            return "ctx.selText over \(configuration.limits.selection) units"
        }
        if let sel = ctx.sel, sel.count != 2 { return "ctx.sel isn't [start, end]" }
        return nil
    }

    static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        }
        switch error {
        case let .keyNotFound(key, context):
            let at = path(context)
            return "missing \(at.isEmpty ? "" : at + ".")\(key.stringValue)"
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            return "wrong type or value at \(path(context))"
        @unknown default:
            return "bad message"
        }
    }
}
