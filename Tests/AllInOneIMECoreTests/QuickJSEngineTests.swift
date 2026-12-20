import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMEQuickJS

struct QuickJSEngineTests {
    static let deepRecursion = "(function down(n) { return down(n + 1) + 1 })(0)"
    static let stackOverflow = "RangeError: Maximum call stack size exceeded"

    func context(memoryLimit: Int = QuickJSEngine.defaultMemoryLimit) throws -> QuickJSContext {
        try #require(QuickJSEngine(memoryLimit: memoryLimit).makeContext() as? QuickJSContext)
    }

    @Test func aTimeLimitStopsALoopThatCantCatchIt() throws {
        let context = try context()
        #expect(context.limitTime(to: 0.2))
        let start = Date()
        let value = context.evaluate("var n = 0; try { for (;;) n++ } catch (e) { 'caught' } finally { var after = 1 }")
        let took = Date().timeIntervalSince(start)
        #expect(value?.isUndefined == true && context.exception?.toString() == "InternalError: interrupted")
        #expect(took >= 0.15 && took < 5, "\(took) s")
        #expect((context.global("n")?.numberValue ?? 0) > 0 && context.global("after")?.isUndefined == true)
        context.evaluate("throw new Error('other')")
        #expect(context.evaluate("1 + 1")?.isUndefined == true && context.exception?.toString() == "InternalError: interrupted")
        #expect(context.limitTime(to: .infinity) && context.evaluate("1 + 1")?.numberValue == 2)
        #expect(context.limitTime(to: 0) && context.evaluate("2")?.isUndefined == true)
        #expect(context.limitTime(to: -.infinity) && context.evaluate("3")?.isUndefined == true)
        #expect(context.limitTime(to: .nan) && context.evaluate("4")?.isUndefined == true)
    }

    @Test func aTimeLimitStopsACallAndWhatItCalls() throws {
        let context = try context()
        var calls = 0
        context.setGlobal("native", context.function { _ in
            calls += 1
            return "spun"
        })
        let run = try #require(context.evaluate("(function () { for (;;) native() })"))
        _ = context.limitTime(to: 0.1)
        #expect(run.call([])?.isUndefined == true && context.exception?.toString() == "InternalError: interrupted")
        #expect(calls > 0)
        let jobs = try self.context()
        _ = jobs.limitTime(to: 0.1)
        jobs.evaluate("var count = 0; (function again() { count++; Promise.resolve().then(again) })()")
        #expect(jobs.exception?.toString() == "InternalError: interrupted")
        #expect((jobs.global("count")?.numberValue ?? 0) > 1)
        let waiting = try self.context()
        _ = waiting.limitTime(to: 0.2)
        let start = Date()
        #expect(waiting.evaluate("(async () => { for (;;) await 0 })(); 'returned'")?.toString() == "returned")
        #expect(waiting.exception?.toString() == "InternalError: interrupted" && Date().timeIntervalSince(start) < 5)
        #expect(waiting.global("Math")?.isObject == true)
    }

    @Test func anotherThreadStopsAScript() throws {
        let context = try context()
        let stop = context.interrupter
        _ = context.limitTime(to: TimeInterval(Timing.longSleep))
        let start = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { stop() }
        context.evaluate("for (;;) {}")
        let took = Date().timeIntervalSince(start)
        #expect(context.exception?.toString() == "InternalError: interrupted" && took < Timing.wellBeforeLongSleep, "\(took) s")
        #expect(context.limitTime(to: .infinity) && context.evaluate("'after'")?.isUndefined == true)
        #expect(context.global("Math")?.isObject == true)
    }

    @Test func aScriptStopsItself() throws {
        let context = try context()
        context.setGlobal("stop", context.function { [unowned context] _ in
            context.interrupt()
            return nil
        })
        context.evaluate("stop(); for (;;) {}")
        #expect(context.exception?.toString() == "InternalError: interrupted")
    }

    @Test func errorsAreMadeWithoutTheScriptsGlobals() throws {
        let context = try context()
        context.evaluate("globalThis.InternalError = function () { return {toString() { return 'spoofed' }} }")
        _ = context.limitTime(to: 0.1)
        context.evaluate("for (;;) {}")
        #expect(context.exception?.toString() == "InternalError: interrupted")
        #expect(context.evaluate("1")?.isUndefined == true && context.exception?.toString() == "InternalError: interrupted")
        #expect(context.exception?.property("name")?.toString() == "InternalError")
        let other = try self.context()
        other.evaluate("globalThis.TypeError = function () { for (;;) {} }")
        _ = other.limitTime(to: 5)
        let start = Date()
        #expect(try #require(other.evaluate("3")).toArray() == nil)
        #expect(other.exception?.toString() == "TypeError: Cannot convert primitive to NSArray")
        #expect(other.exception?.property("name")?.toString() == "TypeError" && Date().timeIntervalSince(start) < 1)
        #expect(try #require(other.evaluate("'text'")).toDictionary() == nil)
        #expect(other.exception?.toString() == "TypeError: Cannot convert primitive to NSDictionary")
    }

    @Test func datesConvertByTheirTimeAlone() throws {
        let context = try context()
        let value = try #require(context.evaluate("""
            var called = 0
            function spoof() { called++; return 0 }
            Date.prototype.getTime = Date.prototype.valueOf = spoof
            var d = new Date(5000)
            d.valueOf = d[Symbol.toPrimitive] = spoof;
            [d, {d}]
            """))
        let items = try #require(value.toArray())
        #expect((items.first as? Date)?.timeIntervalSince1970 == 5)
        #expect(((items.last as? [String: Any])?["d"] as? Date)?.timeIntervalSince1970 == 5)
        #expect(context.global("called")?.numberValue == 0 && context.exception == nil)
    }

    @Test func aMemoryLimit() throws {
        #expect(QuickJSEngine().memoryLimit == 128 << 20 && QuickJSEngine.defaultMemoryLimit == 128 << 20)
        let context = try context(memoryLimit: 16 << 20)
        context.evaluate("(function () { const kept = []; for (;;) kept.push('x'.repeat(1024) + kept.length) })()")
        #expect(context.exception?.toString() == "InternalError: out of memory")
        #expect(context.evaluate("[1, 2, 3].map(x => x * 2).join()")?.toString() == "2,4,6")
        context.evaluate("new ArrayBuffer(64 << 20)")
        #expect(context.exception?.toString() == "InternalError: out of memory")
        context.setGlobal("long", String(repeating: "x", count: 32 << 20))
        #expect(context.exception?.toString() == "InternalError: out of memory")
        #expect(context.evaluate("typeof long")?.toString() == "undefined")
        context.evaluate("var kept = []; for (;;) kept.push('z'.repeat(1024) + kept.length)")
        #expect(context.exception?.toString() == "InternalError: out of memory")
        #expect(context.evaluate("'more'")?.isUndefined == true && context.exception?.toString() == "InternalError: out of memory")
        #expect(try self.context(memoryLimit: 16 << 20).evaluate("'y'.repeat(1 << 20).length")?.numberValue == 1_048_576)
    }

    @Test func deepRecursionThrowsInsteadOfCrashing() throws {
        let context = try context()
        context.evaluate(Self.deepRecursion)
        #expect(context.exception?.toString() == Self.stackOverflow)
        #expect(context.evaluate("'still here'")?.toString() == "still here")
        context.evaluate("JSON.parse('['.repeat(1e6))")
        #expect(context.exception?.property("name")?.toString().map(["RangeError", "SyntaxError"].contains) == true)
        context.evaluate("[".repeated(100_000))
        #expect(context.exception?.property("name")?.toString().map(["RangeError", "SyntaxError"].contains) == true)
        let deep = context.evaluate("let deep = []; for (let i = 0; i < 1e5; i++) deep = [deep]; deep")
        context.evaluate("JSON.stringify(deep)")
        #expect(context.exception?.toString() == Self.stackOverflow)
        var level = try #require(deep?.toArray())
        var depth = 1
        while let inner = level.first as? [Any] {
            level = inner
            depth += 1
        }
        #expect(depth == 257 && level.isEmpty)
    }

    @Test func onThreadsWithLittleStack() throws {
        nonisolated(unsafe) let context = try context()
        nonisolated(unsafe) let deep = try #require(context.evaluate("let deep = []; for (let i = 0; i < 1e5; i++) deep = [deep]; deep"))
        for size in [512 << 10, 256 << 10, 1 << 20, 192 << 10] {
            let done = DispatchSemaphore(value: 0)
            let results = Locked(initialState: [String?]())
            let thread = Thread {
                context.evaluate(Self.deepRecursion)
                let recursion = context.exception?.toString()
                context.evaluate("JSON.stringify(deep)")
                let json = context.exception?.toString()
                var level = deep.toArray() ?? [], depth = 1
                while let inner = level.first as? [Any] {
                    level = inner
                    depth += 1
                }
                results.withLock { $0 = [recursion, json, context.evaluate("'ok'")?.toString(), "\(depth > 32 && depth <= 257)"] }
                done.signal()
            }
            thread.stackSize = size
            thread.start()
            done.wait()
            #expect(results.withLock { $0 } == [Self.stackOverflow, Self.stackOverflow, "ok", "true"], "a \(size >> 10) KB stack")
        }
    }

    @Test func aContextFreesWhatItHolds() throws {
        final class Token: Sendable {}
        weak var held: Token?
        do {
            let token = Token()
            held = token
            let context = try context()
            context.setGlobal("f", context.function { _ in withExtendedLifetime(token) { nil } })
            context.evaluate("f(); var cycle = {}; cycle.self = cycle")
            #expect(held != nil)
        }
        #expect(held == nil)
        let context = try context()
        do {
            let token = Token()
            held = token
            _ = context.function { _ in withExtendedLifetime(token) { nil } }
        }
        #expect(held == nil)
        var kept: (any ScriptValue)?
        do { kept = try self.context().evaluate("({a: [1, 2]})") }
        #expect(kept?.toDictionary()?["a"] as? [Int] == [1, 2])
    }
}

struct OnQuickJSTests {
    static let platform: Platform = {
        var platform = Platform()
        platform.scripts = QuickJSEngine()
        return platform
    }()

    func onQuickJS(_ body: () throws -> Void) throws {
        try Platform.$override.withValue(Self.platform) {
            #expect(Platform.current.scripts is QuickJSEngine)
            try body()
        }
    }

    @Test func inlineCode() throws {
        let tests = InlineCodeTests()
        try onQuickJS {
            try tests.javaScriptIsREPLStyle()
            try tests.javaScriptHasNothingButTheLanguage()
            tests.javaScriptErrorsAreOneLine()
            tests.javaScriptErrorLinesAreTheCodes()
        }
    }

    @Test func plugins() throws {
        let tests = PluginTests()
        try onQuickJS {
            try tests.scriptsGetNothingButFetch()
            try tests.scriptsAreToldTheInterfaceLanguageAndNothingElse()
            try tests.stockQuotes()
        }
    }

    @Test func xe() throws {
        let tests = XEPluginTests()
        try onQuickJS {
            try tests.convertsWithTheDateOfTheRate()
            try tests.readsTheWaysPeopleWriteIt()
            try tests.oneCurrencyOrSeveral()
            try tests.errors()
            try tests.fallsBackToFrankfurter()
            try tests.insideASentence()
        }
    }

    #if os(macOS)
    @Test func pluginLanguageAcceptance() throws {
        let context = PluginLanguageContextAcceptanceTests(), old = PluginLanguageOldPluginAcceptanceTests()
        try onQuickJS {
            try context.chinese()
            try context.english()
            try context.noLanguage()
            for language in Language.allCases where language != .chinese && language != .english {
                try context.otherLanguages(language)
            }
            try context.everyLanguage()
            try context.argumentsLength()
            try context.plainObjectWithLanguage()
            try context.plainEmptyObject()
            try context.namedParameter()
            try context.inputFirst()
            try context.branching()
            try old.unchanged()
            try old.fetching()
            try old.errorsUnchanged()
            old.noRun()
        }
    }
    #endif
}

private extension String {
    func repeated(_ count: Int) -> String { String(repeating: self, count: count) }
}
