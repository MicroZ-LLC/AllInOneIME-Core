#if os(Windows)
import Foundation

enum WindowsCommandLine {
    static func make(_ argv: [String]) throws -> String {
        guard let program = argv.first else { return "" }
        guard !program.contains("\""), !program.contains("\0") else {
            throw WindowsLaunchError.invalidArgument("a `\"` in the program's name")
        }
        var line = "\"" + program + "\""
        for argument in argv.dropFirst() {
            line += " "
            line += try quoted(argument)
        }
        return line
    }

    static func quoted(_ argument: String) throws -> String {
        guard !argument.contains("\0") else { throw WindowsLaunchError.invalidArgument("a NUL character in an argument") }
        var out = "\""
        var backslashes = 0
        for scalar in argument.unicodeScalars {
            if scalar == "\\" {
                backslashes += 1
            } else {
                if scalar == "\"" { out += String(repeating: "\\", count: backslashes + 1) }
                backslashes = 0
            }
            out.unicodeScalars.append(scalar)
        }
        return out + String(repeating: "\\", count: backslashes) + "\""
    }

    static func batch(script: String, arguments: [String]) throws -> String {
        guard !script.contains("\""), !script.hasSuffix("\\"), !script.contains("\0") else {
            throw WindowsLaunchError.invalidArgument("a batch file's name with a `\"` or ending in `\\`")
        }
        guard !script.contains("%") else { throw WindowsLaunchError.invalidArgument("a batch file's path with a `%`") }
        var line = "cmd.exe /e:ON /v:OFF /d /c \"\"" + script + "\""
        for argument in arguments {
            guard !argument.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\r\n" || $0 == "\0" }) else {
                throw WindowsLaunchError.invalidArgument("a line break in an argument to a batch file")
            }
            line += " " + batchArgument(argument)
        }
        return line + "\""
    }

    private static let plain = Set(#"#$*+-./:?@\_"#.unicodeScalars)

    private static func batchArgument(_ argument: String) -> String {
        var quote = argument.isEmpty || argument.hasSuffix("\\")
        for scalar in argument.unicodeScalars {
            let letterOrDigit = ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
            if scalar.isASCII && !letterOrDigit && !plain.contains(scalar) || scalar.properties.generalCategory == .control { quote = true }
        }
        var out = quote ? "\"" : ""
        var backslashes = 0
        for scalar in argument.unicodeScalars {
            if scalar == "\\" {
                backslashes += 1
            } else {
                if scalar == "\"" {
                    out += String(repeating: "\\", count: backslashes) + "\""
                } else if scalar == "%" {
                    out += "%%cd:~,"
                }
                backslashes = 0
            }
            out.unicodeScalars.append(scalar)
        }
        if quote { out += String(repeating: "\\", count: backslashes) + "\"" }
        return out
    }
}
#endif
