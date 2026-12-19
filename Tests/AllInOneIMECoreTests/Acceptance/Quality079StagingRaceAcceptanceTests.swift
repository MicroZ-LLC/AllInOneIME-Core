// POSIX renames and file names only (see Quality079PrivateConfigFilesAcceptanceTests).
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// PR #17's independent review, round 5 (at fdc403a), finding "The final rename can overwrite a file replaced during
/// staging" (Platform/PrivateFiles.swift:272, correctness). A save bound to its read (`writeFollowingLinks`' `readFrom`:
/// `Config.change`, Settings', the Assistant's and sync's patches of config.json, sync's jargon list) checks that the file
/// it read is still the one in its place (by inode), then makes its new file, writes and flushes it (`replace`), then
/// renames it over that place, whatever is there by then. An editor that saves the file meanwhile the usual way (its own
/// new file renamed over it, in the same folder) loses its save: the patch of the bytes read before it takes its place.
///
/// Decided (the review's): a save never replaces a file other than the one it read. Another file there by the time it
/// commits refuses it (it throws, nothing of it is left), the editor's file as the editor saved it.
///
/// The seam: none is needed in the code. A thread of the test's own (`Quality079StagingWatcher`) sees the save's new file
/// appear in the folder (any name that wasn't there before the save) and at once renames the editor's file over the one
/// the save read. The save writes enough (the bytes read, then 32 MB of newlines: what a patch of them could be) for that
/// to land while it is still writing; the watcher proves it did (the new file held fewer bytes than the save writes when
/// the editor's rename was done), or the try doesn't count and is made again. What no test here can reach: an editor's
/// rename between a check made after the staging and the rename itself (For the implementer).
struct Quality079StagingRaceAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    /// What the save writes past the bytes it read: long enough for the editor's rename to land while it writes.
    static let padding = 32 << 20
    /// Tries at most: one whose editor's rename didn't land during the write (a busy machine) is made again.
    static let tries = 8

    /// Where config.json's bytes are.
    enum Placement: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// config.json itself.
        case plain
        /// The file config.json links to, in the user's dotfiles folder.
        case linked
        var testDescription: String { rawValue }
    }

    /// The editor's save: another program's bytes, made beside the file and renamed over it.
    static let editorBytes = Data("""
    {
      "maxTokens" : 2048,
      "typeOut" : true,
      "savedBy" : "an editor"
    }

    """.utf8)

    /// config.json (the user's, `Quality079ConfigWritersAcceptanceTests.userFile`) as `placement` has it; a save bound to
    /// its read (`readFollowingLinks`, then `writeFollowingLinks` with `readFrom`, what every patch of it does) writes the
    /// bytes read and 32 MB more; while it is writing them, an editor renames its own file over the one the save read.
    /// After it: the save threw (refused), the file holds the editor's bytes, nothing the save made is left in the folder,
    /// and config.json is still the link it was. (Fails today: the save goes through, the editor's file is written over by
    /// the save's 32 MB.)
    @Test(arguments: Placement.allCases)
    func aFileAnEditorSavesWhileASaveIsStagingIsNeverWrittenOver(_ placement: Placement) throws {
        var hit = false
        for attempt in 1...Self.tries where !hit {
            let root = try Links.folder("race-\(placement.rawValue)-\(attempt)")
            defer { try? Self.fm.removeItem(at: root) }
            let config = root.appendingPathComponent("allinoneime/config.json")
            let file = placement == .plain ? config : root.appendingPathComponent("dotfiles/config.json")
            let folder = file.deletingLastPathComponent()
            for made in [config.deletingLastPathComponent(), folder] { try Self.fm.createDirectory(at: made, withIntermediateDirectories: true) }
            try Quality079ConfigWritersAcceptanceTests.userFile.write(to: file)
            try Self.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            if placement == .linked { try Self.fm.createSymbolicLink(at: config, withDestinationURL: file) }
            let editor = folder.appendingPathComponent("editor-save.json")
            try Self.editorBytes.write(to: editor)

            let read = try SystemFileOps.readFollowingLinks(config)
            try #require(read.data == Quality079ConfigWritersAcceptanceTests.userFile, "setup: the save didn't read config.json")
            var patch = read.data
            patch.append(Data(repeating: 0x0A, count: Self.padding))
            let total = patch.count

            // The editor's rename, as soon as the save's new file is in the folder; then how much of it was written.
            let seen = Quality079Box<(renamed: Int32, staged: Int)?>(nil)
            let watcher = Quality079StagingWatcher(folder: folder) { staged in
                let renamed = rename(editor.path, file.path) == 0 ? 0 : errno
                var info = stat()
                seen.value = (renamed, stat(staged.path, &info) == 0 ? Int(info.st_size) : -1)
                return true
            }
            var threw: (any Error)?
            do {
                try SystemFileOps.writeFollowingLinks(patch, to: config, readFrom: read.file)
            } catch {
                threw = error
            }
            watcher.stop()
            // Counts only when the editor's file was in place while the save was still writing its own.
            guard let landed = seen.value, landed.renamed == 0, landed.staged >= 0, landed.staged < total else { continue }
            hit = true

            let now = try? Data(contentsOf: file)
            #expect(now == Self.editorBytes,
                    "\(placement): the editor's save, made while this one was staging, was written over: the file holds \(now?.count ?? -1) bytes (the save's \(total), the editor's \(Self.editorBytes.count))")
            #expect(threw != nil, "\(placement): the save went through, though the file it read had been replaced")
            let left = ((try? Self.fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0 != file.lastPathComponent }.sorted()
            #expect(left.isEmpty, "\(placement): left in the folder: \(left)")
            if placement == .linked {
                #expect(Links.isLink(config) && (try? Self.fm.destinationOfSymbolicLink(atPath: config.path)) == file.path,
                        "config.json is no longer the link to the dotfiles file")
            }
        }
        #expect(hit, "setup: in \(Self.tries) tries the editor's rename never landed while the save was writing")
    }
}

/// A value handed between the test and a thread of its own, under a lock.
final class Quality079Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}

/// A thread of the test's own that watches `folder`, listing it over and over, for what wasn't in it when the watcher
/// was made (a save's new file, staged there before its rename), and gives each such name to `act` (as a URL in the
/// folder) as soon as it is seen, again on each listing until `act` says it is done (true), or until `stop`.
final class Quality079StagingWatcher: @unchecked Sendable {
    private let lock = NSLock()
    private var stopping = false
    private let finished = DispatchSemaphore(value: 0)

    init(folder: URL, _ act: @escaping @Sendable (URL) -> Bool) {
        let before = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let thread = Thread { [self] in
            defer { finished.signal() }
            while !isStopping {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                for name in names where !before.contains(name) {
                    if act(folder.appendingPathComponent(name)) { return }
                }
            }
        }
        thread.start()
    }

    private var isStopping: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }

    /// Stops the watching, and waits for its thread to be done.
    func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        finished.wait()
    }
}
#endif
