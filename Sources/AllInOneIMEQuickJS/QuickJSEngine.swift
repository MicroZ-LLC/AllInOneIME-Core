import Foundation
import AllInOneIMEScriptEngine

public struct QuickJSEngine: ScriptEngine {
    public var memoryLimit: Int

    public static let defaultMemoryLimit = 128 << 20

    public init(memoryLimit: Int = QuickJSEngine.defaultMemoryLimit) {
        self.memoryLimit = memoryLimit
    }

    public func makeContext() -> (any ScriptEngineContext)? {
        QuickJSContext(memoryLimit: memoryLimit)
    }
}

public final class QuickJSContext: ScriptEngineContext {
    let runtime: QuickJSRuntime

    init?(memoryLimit: Int) {
        guard let runtime = QuickJSRuntime(memoryLimit: memoryLimit) else { return nil }
        self.runtime = runtime
    }

    public var exception: (any ScriptValue)? { runtime.exception }

    @discardableResult
    public func evaluate(_ source: String) -> (any ScriptValue)? {
        runtime.evaluate(source)
    }

    public func checkSyntax(_ source: String) -> Bool {
        runtime.checkSyntax(source)
    }

    public func global(_ name: String) -> (any ScriptValue)? {
        runtime.global(name)
    }

    public func setGlobal(_ name: String, _ value: Any) {
        runtime.setGlobal(name, value)
    }

    public func function(_ body: @escaping ([any ScriptValue]) -> Any?) -> any ScriptValue {
        runtime.function(body)
    }

    public func limitTime(to seconds: Double) -> Bool {
        runtime.clock.limit(to: seconds)
        return true
    }

    public func interrupt() {
        runtime.clock.interrupt()
    }

    public var interrupter: @Sendable () -> Void {
        let clock = runtime.clock
        return { clock.interrupt() }
    }
}
