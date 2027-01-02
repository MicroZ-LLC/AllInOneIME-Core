import Foundation

public struct MarkdownFolderDestination: NoteDestination {
    public let folder: URL
    public typealias Write = @Sendable (_ data: Data, _ file: URL) throws -> Void
    private let write: Write
    private let roots: VaultRoots
    private let makesFolder: Bool

    public init(
        folder: URL, makesFolder: Bool = false, roots: VaultRoots = .shared,
        write: @escaping Write = MarkdownFolderDestination.writeNew
    ) {
        self.folder = folder
        self.makesFolder = makesFolder
        self.roots = roots
        self.write = write
    }

    public static let writeNew: Write = { data, file in try data.write(to: file, options: .withoutOverwriting) }

    public var name: String {
        Self.name(of: folder, Thread.isMainThread ? roots.cached(folder) : roots.lookUp(folder))
    }

    var nameAtOnce: String { Self.name(of: folder, roots.cached(folder)) }

    static func name(of folder: URL, _ answer: VaultRoots.Answer) -> String {
        answer.isVault ? "Obsidian" : "“" + folder.lastPathComponent + "”"
    }

    public var leavesDevice: Bool { false }

    public func save(_ draft: NoteDraft) async throws -> SavedNoteRef {
        if makesFolder { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        guard Self.isFolder(folder) else { throw NoteError.folderMissing(path: folder.path) }
        let data = Data(Self.document(for: draft).utf8)
        var existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let hidden = folder.appendingPathComponent(".\(UUID().uuidString).allinoneime-note.tmp", isDirectory: false)
        do {
            try write(data, hidden)
        } catch {
            throw failed(error, leaving: hidden)
        }
        for _ in 0..<1000 {
            let name = Self.fileName(for: draft, existing: existing)
            let file = folder.appendingPathComponent(name, isDirectory: false)
            do {
                try Self.place(hidden, at: file)
            } catch  where Self.isTaken(error) {
                existing.insert(name)
                continue
            } catch {
                throw failed(error, leaving: hidden)
            }
            let answer = roots.lookUp(folder, fresh: true)
            return SavedNoteRef(
                id: file.absoluteString, title: NotesFormat.title(of: draft.text),
                destinationName: Self.name(of: folder, answer))
        }
        try? FileManager.default.removeItem(at: hidden)
        throw CocoaError(.fileWriteFileExists)
    }

    private func failed(_ error: Error, leaving hidden: URL) -> Error {
        try? FileManager.default.removeItem(at: hidden)
        return Self.isFolder(folder) ? error : NoteError.folderMissing(path: folder.path)
    }

    static func place(_ hidden: URL, at file: URL) throws {
        do {
            try Platform.current.files.swap(hidden, into: file, exists: false)
            return
        } catch  where isTaken(error) {
            throw error
        } catch {
            try placeByLink(hidden, at: file)
        }
    }

    private static func placeByLink(_ hidden: URL, at file: URL) throws {
        try FileManager.default.linkItem(at: hidden, to: file)
        try? FileManager.default.removeItem(at: hidden)
    }

    static func isTaken(_ error: Error) -> Bool {
        if let error = error as? POSIXError { return error.code == .EEXIST }
        if let error = error as? CocoaError {
            if error.code == .fileWriteFileExists { return true }
            if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
                return underlying.domain == NSPOSIXErrorDomain && underlying.code == Int(POSIXErrorCode.EEXIST.rawValue)
            }
        }
        return false
    }

    public func check() async throws -> String {
        guard Self.isFolder(folder) else { throw NoteError.folderMissing(path: folder.path) }
        return name
    }

    static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    static let maxNameBytes = 255

    public static func fileName(for draft: NoteDraft, existing: Set<String>) -> String {
        var base = sanitized(NotesFormat.title(of: draft.text))
        if base.isEmpty { base = timeName(draft) }
        let taken = Set(
            existing.flatMap { name -> [String] in
                var names = [folded(name)]
                if name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > ".icloud".count + 1 {
                    names.append(folded(String(name.dropFirst().dropLast(".icloud".count))))
                }
                return names
            })
        var number = 1
        while true {
            let suffix = (number == 1 ? "" : " \(number)") + ".md"
            let name = fitted(base, bytes: maxNameBytes - suffix.utf8.count) + suffix
            if !taken.contains(folded(name)) { return name }
            number += 1
        }
    }

    public static func document(for draft: NoteDraft) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = draft.timeZone
        let text = draft.text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return "---\ncreated: \(formatter.string(from: draft.created))\n---\n" + text
    }

    public static func vaultRoot(of folder: URL) -> URL? {
        var current = folder.resolvingSymlinksInPath().standardizedFileURL
        guard let volume = device(of: current) else { return nil }
        while true {
            if isFolder(current.appendingPathComponent(".obsidian", isDirectory: true)) { return current }
            let parent = current.deletingLastPathComponent().standardizedFileURL
            if parent.path == current.path || current.path == "/" || current.path.isEmpty { return nil }
            guard device(of: parent) == volume else { return nil }
            current = parent
        }
    }

    private static func device(of url: URL) -> UInt64? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemNumber] as? NSNumber)?.uint64Value
    }

    public static func openURL(for file: URL) -> URL {
        let folder = file.deletingLastPathComponent()
        let answer = Thread.isMainThread ? VaultRoots.shared.cached(folder) : VaultRoots.shared.lookUp(folder, fresh: true)
        guard answer.isVault else { return file }
        let path = file.standardizedFileURL.path.addingPercentEncoding(withAllowedCharacters: unreserved) ?? file.path
        return URL(string: "obsidian://open?path=" + path) ?? file
    }

    public static func openableFile(_ file: URL, in folder: URL) -> URL? {
        guard file.isFileURL else { return nil }
        let resolved = file.resolvingSymlinksInPath().standardizedFileURL
        let inside = folder.resolvingSymlinksInPath().standardizedFileURL.path
        guard resolved.pathExtension.lowercased() == "md", resolved.path.hasPrefix(inside.hasSuffix("/") ? inside : inside + "/"),
            (try? resolved.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        else { return nil }
        return resolved
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static let forbidden = Set("/\\:*?\"<>|#^[]".unicodeScalars)

    private static let reserved: Set<String> = {
        let digits = (0...9).map(String.init) + ["¹", "²", "³"]
        return Set(["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"] + digits.map { "COM" + $0 } + digits.map { "LPT" + $0 })
    }()

    private static func isDroppedFormat(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.properties.generalCategory == .format else { return false }
        return !(scalar.value == 0x200C || scalar.value == 0x200D || (0xE0020...0xE007F).contains(scalar.value))
    }

    static func sanitized(_ title: String) -> String {
        var out = ""
        for scalar in title.unicodeScalars where !isDroppedFormat(scalar) {
            let control = scalar.properties.generalCategory == .control
            out.unicodeScalars.append(forbidden.contains(scalar) || control ? "-" : scalar)
        }
        return deviceNameAvoided(trimmed(out))
    }

    private static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
    }

    private static func deviceNameAvoided(_ name: String) -> String {
        let stem = name.prefix { $0 != "." }
        guard reserved.contains(stem.uppercased()) else { return name }
        return stem + "_" + name.dropFirst(stem.count)
    }

    private static func fitted(_ base: String, bytes: Int) -> String {
        guard base.utf8.count > bytes else { return base }
        var cut = ""
        for character in base {
            if cut.utf8.count + String(character).utf8.count > bytes { break }
            cut.append(character)
        }
        let fitted = trimmed(cut)
        return fitted.isEmpty ? "Note" : fitted
    }

    private static func folded(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func timeName(_ draft: NoteDraft) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = draft.timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: draft.created)
        func two(_ n: Int?) -> String { n.map { $0 < 10 ? "0\($0)" : "\($0)" } ?? "00" }
        return "Note \(c.year ?? 0)-\(two(c.month))-\(two(c.day)) \(two(c.hour))\(two(c.minute))"
    }
}

extension NoteDestination {
    var nameAtOnce: String { (self as? MarkdownFolderDestination)?.nameAtOnce ?? name }
}
