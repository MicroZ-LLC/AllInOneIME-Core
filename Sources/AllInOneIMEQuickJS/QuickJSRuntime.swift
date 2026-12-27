import Foundation
import AllInOneIMEScriptEngine
internal import CQuickJS

final class QuickJSRuntime {
    let rt: OpaquePointer
    let ctx: OpaquePointer
    private var functionClass: JSClassID = 0
    private var thrown: JSValue?
    private var depth = 0
    private var jobsLeft = false
    private(set) var stackFloor: UInt = 0
    let clock = ScriptClock()
    private let memory: MemoryBudget
    private(set) var dateTime = QJS_Undefined()

    static let fileName = "<allinoneime>"

    init?(memoryLimit: Int) {
        let memory = MemoryBudget(limit: memoryLimit)
        guard let rt = memory.newRuntime() else { return nil }
        guard let ctx = JS_NewContext(rt) else {
            JS_FreeRuntime(rt)
            return nil
        }
        self.rt = rt
        self.ctx = ctx
        self.memory = memory
        JS_SetContextOpaque(ctx, Unmanaged.passUnretained(self).toOpaque())
        JS_SetInterruptHandler(
            rt,
            { _, opaque in
                guard let opaque else { return 0 }
                return Unmanaged<ScriptClock>.fromOpaque(opaque).takeUnretainedValue().isUp ? 1 : 0
            }, Unmanaged.passUnretained(clock).toOpaque())
        JS_NewClassID(rt, &functionClass)
        var definition = JSClassDef(
            class_name: nil,
            finalizer: { _, holder in
                var id: JSClassID = 0
                if let body = JS_GetAnyOpaque(holder, &id) { Unmanaged<NativeFunction>.fromOpaque(body).release() }
            }, gc_mark: nil, call: nil, exotic: nil)
        "AllInOneIMENativeFunction".withCString { name in
            definition.class_name = name
            _ = JS_NewClass(rt, functionClass, &definition)
        }
        let global = JS_GetGlobalObject(ctx)
        let date = JS_GetPropertyStr(ctx, global, "Date")
        let prototype = JS_GetPropertyStr(ctx, date, "prototype")
        let getTime = JS_GetPropertyStr(ctx, prototype, "getTime")
        [prototype, date, global].forEach { JS_FreeValue(ctx, $0) }
        if JS_IsFunction(ctx, getTime) { dateTime = getTime } else { JS_FreeValue(ctx, getTime) }
        dropException()
    }

    deinit {
        JS_FreeValue(ctx, dateTime)
        if let thrown { JS_FreeValue(ctx, thrown) }
        JS_FreeContext(ctx)
        JS_FreeRuntime(rt)
    }

    func enter<T>(_ body: () -> T) -> T {
        if depth == 0 {
            let stack = ThreadStack.current()
            JS_SetMaxStackSize(rt, stack.scriptLimit)
            JS_UpdateStackTop(rt)
            stackFloor = stack.floor
            memory.reset()
        }
        depth += 1
        defer { depth -= 1 }
        let result = body()
        if depth == 1 {
            var context: OpaquePointer?
            while !clock.isUp && JS_IsJobPending(rt) {
                if JS_ExecutePendingJob(rt, &context) < 0 { takeException() }
            }
            let left = JS_IsJobPending(rt)
            if left && !jobsLeft { throwError(.internal, "interrupted") }
            jobsLeft = left
        }
        return result
    }

    func run(_ script: () -> JSValue) -> QuickJSValue {
        enter {
            guard !clock.isUp else {
                throwError(.internal, "interrupted")
                return QuickJSValue(self, QJS_Undefined())
            }
            return wrap(script())
        }
    }

    var exception: QuickJSValue? {
        thrown.map { QuickJSValue(self, JS_DupValue(ctx, $0)) }
    }

    func takeException() {
        var error = JS_GetException(ctx)
        if JS_IsUninitialized(error) {
            _ = JS_ThrowOutOfMemory(ctx)
            error = JS_GetException(ctx)
            if JS_IsUninitialized(error) { error = QJS_Null() }
        }
        addLine(to: error)
        if let thrown { JS_FreeValue(ctx, thrown) }
        thrown = error
    }

    func dropException() {
        JS_FreeValue(ctx, JS_GetException(ctx))
    }

    func wrap(_ value: JSValue) -> QuickJSValue {
        if JS_IsException(value) {
            takeException()
            return QuickJSValue(self, QJS_Undefined())
        }
        return QuickJSValue(self, value)
    }

    private func addLine(to error: JSValue) {
        guard JS_IsError(error), JS_IsObject(error) else { return }
        let has = JS_GetPropertyStr(ctx, error, "line")
        defer { JS_FreeValue(ctx, has) }
        guard JS_IsUndefined(has) else {
            if JS_IsException(has) { dropException() }
            return
        }
        let stack = JS_GetPropertyStr(ctx, error, "stack")
        defer { JS_FreeValue(ctx, stack) }
        guard JS_IsString(stack), let text = string(stack) else {
            if JS_IsException(stack) { dropException() }
            return
        }
        for frame in text.split(whereSeparator: \.isNewline) {
            guard let file = frame.range(of: Self.fileName + ":", options: .backwards) else { continue }
            let rest = frame[file.upperBound...]
            let place = rest.hasSuffix(")") ? rest.dropLast() : rest
            let parts = place.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, Int(parts[1]) != nil, let line = Int32(parts[0]) else { continue }
            JS_DefinePropertyValueStr(ctx, error, "line", JS_NewInt32(ctx, line), Int32(JS_PROP_CONFIGURABLE | JS_PROP_WRITABLE))
            return
        }
    }

    func evaluate(_ source: String) -> QuickJSValue {
        run { eval(source, flags: Int32(JS_EVAL_TYPE_GLOBAL)) }
    }

    func checkSyntax(_ source: String) -> Bool {
        enter {
            let compiled = eval(source, flags: Int32(JS_EVAL_TYPE_GLOBAL | JS_EVAL_FLAG_COMPILE_ONLY))
            if JS_IsException(compiled) {
                dropException()
                return false
            }
            JS_FreeValue(ctx, compiled)
            return true
        }
    }

    private func eval(_ source: String, flags: Int32) -> JSValue {
        source.utf8CString.withUnsafeBufferPointer { code in
            JS_Eval(ctx, code.baseAddress, code.count - 1, Self.fileName, flags)
        }
    }

    func global(_ name: String) -> QuickJSValue {
        enter {
            let global = JS_GetGlobalObject(ctx)
            defer { JS_FreeValue(ctx, global) }
            return wrap(JS_GetPropertyStr(ctx, global, name))
        }
    }

    func setGlobal(_ name: String, _ value: Any) {
        enter {
            let global = JS_GetGlobalObject(ctx)
            defer { JS_FreeValue(ctx, global) }
            if JS_SetPropertyStr(ctx, global, name, makeValue(value)) < 0 { takeException() }
        }
    }

    func function(_ body: @escaping ([any ScriptValue]) -> Any?) -> QuickJSValue {
        enter {
            var holder = JS_NewObjectClass(ctx, functionClass)
            guard !JS_IsException(holder) else { return wrap(holder) }
            defer { JS_FreeValue(ctx, holder) }
            JS_SetOpaque(holder, Unmanaged.passRetained(NativeFunction(body)).toOpaque())
            return wrap(
                JS_NewCFunctionData(
                    ctx,
                    { ctx, _, count, arguments, _, data in
                        guard let ctx, let data, let me = JS_GetContextOpaque(ctx) else { return QJS_Undefined() }
                        var id: JSClassID = 0
                        guard let body = JS_GetAnyOpaque(data[0], &id) else { return QJS_Undefined() }
                        let runtime = Unmanaged<QuickJSRuntime>.fromOpaque(me).takeUnretainedValue()
                        let function = Unmanaged<NativeFunction>.fromOpaque(body).takeUnretainedValue()
                        let values = (0..<Int(count)).map { QuickJSValue(runtime, JS_DupValue(ctx, arguments![$0])) }
                        return runtime.enter { runtime.makeValue(function.body(values)) }
                    }, 0, 0, 1, &holder))
        }
    }
}

final class ScriptClock: @unchecked Sendable {
    private let lock = NSLock()
    private var deadline: UInt64?
    private var interrupted = false

    var isUp: Bool {
        lock.withLock {
            if interrupted { return true }
            guard let deadline else { return false }
            return DispatchTime.now().uptimeNanoseconds >= deadline
        }
    }

    func limit(to seconds: Double) {
        let now = DispatchTime.now().uptimeNanoseconds
        lock.withLock {
            if seconds.isNaN || seconds <= 0 {
                deadline = now
            } else if seconds * 1e9 >= Double(UInt64.max - now) {
                deadline = nil
            } else {
                deadline = now + UInt64(seconds * 1e9)
            }
        }
    }

    func interrupt() {
        lock.withLock { interrupted = true }
    }
}

final class NativeFunction {
    let body: ([any ScriptValue]) -> Any?

    init(_ body: @escaping ([any ScriptValue]) -> Any?) { self.body = body }
}
