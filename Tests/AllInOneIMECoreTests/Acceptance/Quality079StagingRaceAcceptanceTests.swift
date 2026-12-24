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

struct Quality079StagingRaceAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    static let padding = 32 << 20
    static let tries = 8

    enum Placement: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case plain
        case linked
        var testDescription: String { rawValue }
    }

    static let editorBytes = Data("""
    {
      "maxTokens" : 2048,
      "typeOut" : true,
      "savedBy" : "an editor"
    }

    """.utf8)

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

final class Quality079Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}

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

    func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        finished.wait()
    }
}
#endif
