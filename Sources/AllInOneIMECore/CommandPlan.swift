import Foundation

public struct CommandPlan: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        case text(String)
        case inner(Int)
    }

    public struct Inner: Equatable, Sendable {
        public var command: Command
        public var argument: String
    }

    public var parts: [Part]
    public var inner: [Inner]

    public var isEmpty: Bool { inner.isEmpty }

    public static func canBeInner(_ command: Command) -> Bool {
        if command.kind == .snippet { return command.snippet?.canBeInner == true }
        return command.kind == .run && command.script == nil
    }

    static func takesNoArgument(_ command: Command) -> Bool {
        command.kind == .snippet && command.snippet?.needs.contains(.input) != true
    }

    public static func make(_ text: String, commands: [Command], trigger: Character? = "@") -> CommandPlan {
        let inners = Dictionary(commands.filter(canBeInner).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var parts: [Part] = []
        var inner: [Inner] = []
        var literal = ""
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let afterWordChar = i > 0 && chars[i - 1].isASCII && (chars[i - 1].isLetter || chars[i - 1].isNumber)
            if let trigger, c == trigger, !afterWordChar {
                var j = i + 1
                while j < chars.count, chars[j].isASCII, chars[j].isLetter || j > i + 1 && chars[j].isNumber { j += 1 }
                let name = String(chars[(i + 1)..<j]).lowercased()
                if let command = inners[name], takesNoArgument(command) {
                    if j == chars.count || chars[j].isWhitespace || chars[j].isPunctuation || chars[j].isSymbol {
                        if !literal.isEmpty { parts.append(.text(literal)) }
                        literal = ""
                        parts.append(.inner(inner.count))
                        inner.append(Inner(command: command, argument: ""))
                        i = j
                        continue
                    }
                }
                let start = j < chars.count && chars[j] == " " ? j + 1 : j
                if let command = inners[name], !takesNoArgument(command), j < chars.count, chars[j] == " " || "「“\"".contains(chars[j]),
                    let (argument, end) = Self.argument(chars, from: start, trigger: trigger)
                {
                    if !argument.isEmpty {
                        if !literal.isEmpty { parts.append(.text(literal)) }
                        literal = ""
                        parts.append(.inner(inner.count))
                        inner.append(Inner(command: command, argument: argument))
                        i = end
                        continue
                    }
                }
            }
            literal.append(c)
            i += 1
        }
        if !literal.isEmpty { parts.append(.text(literal)) }
        return CommandPlan(parts: parts, inner: inner)
    }

    static func argument(_ chars: [Character], from start: Int, trigger: Character = "@") -> (String, Int)? {
        guard start < chars.count else { return nil }
        let quotes: [Character: Character] = ["「": "」", "\"": "\"", "“": "”"]
        if let close = quotes[chars[start]] {
            guard let end = chars[(start + 1)...].firstIndex(of: close) else { return nil }
            let text = String(chars[(start + 1)..<end]).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : (text, end + 1)
        }
        func word(at i: Int) -> Int {
            var k = i
            while k < chars.count, chars[k].isASCII, chars[k] != " ", chars[k] != trigger, !chars[k].isNewline { k += 1 }
            return k
        }
        var end = word(at: start)
        guard end > start else { return nil }
        while end < chars.count, chars[end] == " " {
            let next = word(at: end + 1)
            let token = chars[(end + 1)..<next]
            guard next > end + 1, !token.contains(where: { $0.isLowercase }) else { break }
            end = next
        }
        while end > start, ",.;:!?".contains(chars[end - 1]) { end -= 1 }
        return end > start ? (String(chars[start..<end]), end) : nil
    }

    public func input(outputs: [String]) -> String {
        parts.map { part in
            switch part {
            case let .text(text): return text
            case let .inner(index): return index < outputs.count ? outputs[index] : ""
            }
        }.joined()
    }
}

public enum CommandPipelineError: Error, LocalizedError, Equatable {
    case inner(String, String)

    public var errorDescription: String? {
        switch self {
        case let .inner(name, message): return UIText.commandPrefix + "\(name): \(message)"
        }
    }
}

public enum CommandPipeline {
    public typealias Inner = @Sendable (Command, String) -> AsyncThrowingStream<ConversionUpdate, Error>
    public typealias Outer = @Sendable (String) -> AsyncThrowingStream<ConversionUpdate, Error>

    public static func run(_ plan: CommandPlan, inner: @escaping Inner, outer: @escaping Outer)
        -> AsyncThrowingStream<ConversionUpdate, Error>
    {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let outputs = try await withThrowingTaskGroup(of: (Int, String).self) { group in
                        for (index, step) in plan.inner.enumerated() {
                            group.addTask {
                                var text = ""
                                do {
                                    for try await update in inner(step.command, step.argument) where update.isFinal {
                                        text = update.result.versions.first?.text ?? ""
                                    }
                                } catch {
                                    let message = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                                    throw CommandPipelineError.inner(step.command.name, message)
                                }
                                return (index, text)
                            }
                        }
                        var outputs = [String](repeating: "", count: plan.inner.count)
                        for try await (index, text) in group { outputs[index] = text }
                        return outputs
                    }
                    try Task.checkCancellation()
                    for try await update in outer(plan.input(outputs: outputs)) {
                        continuation.yield(update)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
