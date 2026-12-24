import Foundation

public enum InlineCode {
    public static let javaScriptHostOption = "--run-js"

    public static func definition(for command: Command,
                                  executable: String = Bundle.main.executablePath ?? CommandLine.arguments[0]) -> CustomCommand? {
        guard command == .js else { return nil }
        return CustomCommand(name: command.name, type: .run, argv: [executable, javaScriptHostOption], stdin: CustomCommand.placeholder,
                             ascii: true, timeoutSeconds: CustomCommand.defaultTimeout)
    }

    static let javaScriptPrelude = #"""
        (function (write) {
          function key(name) {
            return /^[A-Za-z_$][\w$]*$/.test(name) ? name : JSON.stringify(name);
          }
          function literal(value, depth, seen) {
            switch (typeof value) {
              case "string": return JSON.stringify(value);
              case "bigint": return value + "n";
              case "number": return Object.is(value, -0) ? "-0" : String(value);
              case "symbol": return value.toString();
              case "function": return "[Function" + (value.name ? ": " + value.name : "") + "]";
              case "object": break;
              default: return String(value);
            }
            if (value === null) return "null";
            if (seen.indexOf(value) >= 0) return "[Circular]";
            if (value instanceof Date) return isNaN(value) ? "Invalid Date" : value.toISOString();
            if (value instanceof RegExp || value instanceof Error) return String(value);
            if (depth > 4) return Array.isArray(value) ? "[Array]" : "[Object]";
            var inner = function (item) { return literal(item, depth + 1, seen.concat([value])); };
            if (Array.isArray(value)) return "[" + Array.from(value, inner).join(", ") + "]";
            if (value instanceof Map) {
              return "Map {" + Array.from(value, function (entry) {
                return inner(entry[0]) + " => " + inner(entry[1]);
              }).join(", ") + "}";
            }
            if (value instanceof Set) return "Set {" + Array.from(value, inner).join(", ") + "}";
            if (ArrayBuffer.isView(value) && "length" in value) {
              return value.constructor.name + " [" + Array.from(value, inner).join(", ") + "]";
            }
            var prototype = Object.getPrototypeOf(value);
            var name = value[Symbol.toStringTag] || (prototype === Object.prototype || prototype === null ? ""
              : (prototype.constructor && prototype.constructor.name) || "");
            var body = "{" + Object.keys(value).map(function (k) { return key(k) + ": " + inner(value[k]); }).join(", ") + "}";
            return name ? name + " " + body : body;
          }
          function show(value) {
            return typeof value === "string" ? value : typeof value === "bigint" ? String(value) : literal(value, 0, []);
          }
          function line(args) { return Array.prototype.map.call(args, show).join(" "); }
          var print = function () { write(line(arguments), false); };
          var warn = function () { write(line(arguments), true); };
          globalThis.console = { log: print, info: print, debug: print, dir: print, warn: warn, error: warn, trace: warn };
          return {
            show: show,
            describe: function (error) {
              try { return error instanceof Error ? String(error) : show(error); } catch (_) { return "error"; }
            }
          };
        })
        """#

    static func runJavaScript(_ code: String, print: @escaping (String) -> Void, warn: @escaping (String) -> Void,
                              engine: any ScriptEngine = Platform.current.scripts) throws {
        guard let context = engine.makeContext() else { throw InlineCodeError("JavaScript is not available") }
        let write = context.function { arguments in
            let text = arguments.first?.toString() ?? "undefined"
            arguments.count > 1 && arguments[1].boolValue ? warn(text) : print(text)
            return nil
        }
        guard let helpers = context.evaluate(javaScriptPrelude)?.call([write]), context.exception == nil,
              let show = helpers.property("show"), let describe = helpers.property("describe")
        else { throw InlineCodeError("JavaScript is not available") }

        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let asObject = trimmed.hasPrefix("{") && trimmed.hasSuffix("}") && context.checkSyntax("(" + trimmed + ")")
        let value = context.evaluate(asObject ? "(" + trimmed + ")" : code)
        if context.exception == nil, let value, !value.isUndefined {
            let text = show.call([value])
            if context.exception == nil, let text = text?.toString() { print(text) }
        }
        guard let exception = context.exception else { return }
        var message = describe.call([exception])?.toString() ?? "error"
        message = message.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if message.isEmpty { message = "error" }
        if trimmed.contains(where: \.isNewline), let line = exception.property("line")?.numberValue {
            message += " (line \(line.isFinite ? Int32(truncatingIfNeeded: Int64(line.truncatingRemainder(dividingBy: 4_294_967_296))) : 0))"
        }
        throw InlineCodeError(message)
    }

    static func evaluateJavaScript(_ code: String) throws -> String {
        var lines: [String] = []
        try runJavaScript(code, print: { lines.append($0) }, warn: { _ in })
        return lines.joined(separator: "\n")
    }

    public static func runJavaScriptHost() -> Int32 {
        func write(_ text: String, to handle: FileHandle) { handle.write(Data((text + "\n").utf8)) }
        let code = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        do {
            try runJavaScript(code, print: { write($0, to: .standardOutput) }, warn: { write($0, to: .standardError) })
            return 0
        } catch {
            write((error as? LocalizedError)?.errorDescription ?? "\(error)", to: .standardError)
            return 1
        }
    }
}

public struct InlineCodeError: Error, LocalizedError, Equatable, Sendable {
    public var message: String

    public init(_ message: String) { self.message = message }

    public var errorDescription: String? { message }
}
