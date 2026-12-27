import Foundation

public enum CorePaths {
    public static var home: URL {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        #else
        FileManager.default.homeDirectoryForCurrentUser
        #endif
    }

    public static func isAbsolute(_ path: String) -> Bool {
        #if os(Windows)
        let start = Array(path.prefix(3))
        func separator(_ character: Character) -> Bool { character == "/" || character == "\\" }
        if start.count == 3, start[0].isASCII, start[0].isLetter, start[1] == ":", separator(start[2]) { return true }
        return start.count >= 2 && separator(start[0]) && separator(start[1])
        #else
        return path.hasPrefix("/")
        #endif
    }

    public static func isSeparator(_ character: Character) -> Bool {
        #if os(Windows)
        character == "/" || character == "\\"
        #else
        character == "/"
        #endif
    }

    public static func components(_ path: String) -> [Substring] { path.split(whereSeparator: isSeparator) }

    public static func windowsWritten(_ path: String) -> String {
        let start = Array(path.prefix(3))
        let drive = start.count == 3 && start[0].isASCII && start[0].isLetter && start[1] == ":" && start[2] == "/"
        guard drive || path.hasPrefix("//") else { return path }
        return path.replacingOccurrences(of: "/", with: "\\")
    }

    public static func windowsExpanded(_ path: String, environment: [String: String]) -> String {
        var expanded = "", rest = Substring(path)
        while let start = rest.firstIndex(of: "%"), let end = rest[rest.index(after: start)...].firstIndex(of: "%") {
            let name = String(rest[rest.index(after: start)..<end])
            expanded += rest[..<start]
            if let value = environment.first(where: { !name.isEmpty && $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value {
                expanded += value
                rest = rest[rest.index(after: end)...]
            } else {
                expanded += "%"
                rest = rest[rest.index(after: start)...]
            }
        }
        return expanded + rest
    }

    public static func climbs(_ part: Substring) -> Bool {
        #if os(Windows)
        if part != ".", part.allSatisfy({ $0 == "." || $0 == " " }) || part.contains(":") || isDeviceName(part) { return true }
        #endif
        return part == ".."
    }

    static func isDeviceName(_ part: Substring) -> Bool {
        var base = part.prefix { $0 != "." }
        while base.last == " " { base = base.dropLast() }
        let name = base.uppercased()
        if ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"].contains(name) { return true }
        guard name.count == 4, name.hasPrefix("COM") || name.hasPrefix("LPT"), let digit = name.last else { return false }
        return ("1"..."9").contains(digit)
    }

    public static func isPlainRelative(_ path: String) -> Bool {
        let start = Array(path.prefix(2))
        guard let first = start.first, !path.contains("\0"), !isAbsolute(path), first != "/", first != "\\" else { return false }
        if start.count == 2, first.isASCII, first.isLetter, start[1] == ":" { return false }
        return !components(path).contains(where: climbs)
    }

    public static func file(_ path: String, in folder: URL) -> URL? {
        guard isPlainRelative(path), components(path).contains(where: { $0 != "." }) else { return nil }
        return folder.appendingPathComponent(isSeparator("\\") ? path.replacingOccurrences(of: "\\", with: "/") : path)
    }

    public static var configDir: URL {
        #if os(macOS)
        home.appendingPathComponent(".config/allinoneime", isDirectory: true)
        #elseif os(Windows)
        windows("APPDATA")
        #else
        xdg("XDG_CONFIG_HOME", ".config")
        #endif
    }

    public static var dataDir: URL {
        #if os(macOS)
        home.appendingPathComponent("Library/Application Support/AllInOneIME", isDirectory: true)
        #elseif os(Windows)
        windows("LOCALAPPDATA")
        #else
        xdg("XDG_DATA_HOME", ".local/share")
        #endif
    }

    public static var logsDir: URL {
        #if os(macOS)
        home.appendingPathComponent("Library/Logs/AllInOneIME", isDirectory: true)
        #elseif os(Windows)
        windows("LOCALAPPDATA").appendingPathComponent("Logs", isDirectory: true)
        #else
        xdg("XDG_STATE_HOME", ".local/state").appendingPathComponent("logs", isDirectory: true)
        #endif
    }

    public static var cacheDir: URL {
        #if os(macOS)
        home.appendingPathComponent("Library/Caches/AllInOneIME", isDirectory: true)
        #elseif os(Windows)
        windows("LOCALAPPDATA").appendingPathComponent("Cache", isDirectory: true)
        #else
        xdg("XDG_CACHE_HOME", ".cache")
        #endif
    }

    #if os(Windows)
    private static func windows(_ variable: String) -> URL {
        let base =
            ProcessInfo.processInfo.environment[variable].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? home.appendingPathComponent("AppData/" + (variable == "APPDATA" ? "Roaming" : "Local"), isDirectory: true)
        return base.appendingPathComponent("AllInOneIME", isDirectory: true)
    }
    #elseif !os(macOS)
    private static func xdg(_ variable: String, _ fallback: String) -> URL {
        let base =
            ProcessInfo.processInfo.environment[variable].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appendingPathComponent(fallback, isDirectory: true)
        return base.appendingPathComponent("allinoneime", isDirectory: true)
    }
    #endif
}
