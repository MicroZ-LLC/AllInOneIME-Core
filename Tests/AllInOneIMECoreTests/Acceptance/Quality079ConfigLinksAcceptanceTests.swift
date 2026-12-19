// POSIX links and file modes only (see Quality079PrivateConfigFilesAcceptanceTests).
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, round 2: the user-managed config files whose link a write follows (the opt-in: config.json,
/// every writer of it; jargon.txt, `Config.jargonURL`, which the user may point anywhere: CorePaths' "what the user
/// edits"). Two findings:
/// - "Retargeting a config symlink during a save can overwrite another config" (AIConfig.swift:564): `patchingFile` reads
///   the file through the link, then the private write resolves the link again after the edits. A link re-pointed from
///   A to B in between (a dotfiles tool switching profiles) gets A's patched bytes written into B, even a B that could
///   not be read. Decided: the write is bound to the file that supplied the bytes (resolved once, written there), or the
///   save is refused when the link changed. Never A's bytes in B.
/// - "Symlink hop limit can replace an intermediate link" (PrivateFiles.swift:67): after 32 links `linkedFile` gives back
///   the path it reached even when that is a link still; the write then renames over that link. Decided: a chain of
///   more than 32 links is refused (the write throws), no link replaced, nothing made.
///
/// The seam for the first: `AIConfig.patchingFile`'s `change`, which runs after the read and before the write (every
/// patching writer of config.json goes through it: `Config.change`, Settings' save, English words, the Assistant, iCloud
/// sync, the migrations). No new hook is needed: the test re-points the link from inside `change`.
struct Quality079ConfigLinksAcceptanceTests {
    static var fm: FileManager { .default }
    var fm: FileManager { .default }

    static func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }
    static func isLink(_ url: URL) -> Bool { (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeSymbolicLink }
    static func exists(_ url: URL) -> Bool { (try? fm.attributesOfItem(atPath: url.path)) != nil }

    /// A new folder of the test's own, by its path with no link in it (`realpath`: the Mac's temporary folder is under
    /// /var, a link to /private/var, which the system counts among a path's links: a chain of 32 there is 33).
    static func folder(_ name: String) throws -> URL {
        let url = TestScratch.temporary("aio-q079-links-\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        guard let real = realpath(url.path, nil) else { return url }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    /// The bytes of `url` and its mode, read even when it is 000 (its mode put back after).
    static func contentAndMode(_ url: URL) -> (data: Data?, mode: Int?) {
        let before = mode(url)
        if let before, before & 0o400 == 0 { try? fm.setAttributes([.posixPermissions: before | 0o400], ofItemAtPath: url.path) }
        defer { if let before { try? fm.setAttributes([.posixPermissions: before], ofItemAtPath: url.path) } }
        return (try? Data(contentsOf: url), before)
    }

    /// The JSON object in `data`.
    static func object(_ data: Data?) -> [String: Any]? {
        data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    // MARK: - A link re-pointed between the read and the write

    /// Profile A, the one the link points to when the save starts: the user's config (`maxTokens` 1234, `typeOut` false).
    static let profileA = Quality079ConfigWritersAcceptanceTests.userFile
    /// Profile B, which a dotfiles tool switches the link to during the save.
    static let profileB = Data("""
    {
      "maxTokens" : 4321,
      "provider" : "openai",
      "typeOut" : false
    }

    """.utf8)

    /// What B is when the link is switched to it: readable (0644), or a file this process can't read (000).
    enum ProfileB: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readable, unreadable
        var testDescription: String { rawValue }
    }

    /// config.json links to A; a save (`patchingFile`, `typeOut` set) reads A, and before its write the link is switched
    /// to B. B keeps its bytes and its mode; the link stays a link to B (it isn't the save's to switch back or replace);
    /// and A is either untouched (the save refused: it threw) or holds the save's change and the rest of A, its mode
    /// kept as a linked file's is (the save bound to A). (Fails today: B gets A's patched bytes, `maxTokens` 1234 and
    /// `typeOut` true, B's own settings gone.)
    @Test func aLinkRepointedDuringASaveNeverGetsTheOtherProfilesBytes() throws {
        try Self.checkRepointed(to: .readable)
    }

    /// The same with a B this process can't read (000): the save could never have read B, and still B mustn't get A's
    /// bytes. (Fails today as above: B, 000, holds A's patched bytes.) Skipped, visibly, for root.
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aLinkRepointedDuringASaveToAnUnreadableFileNeverGetsTheOtherProfilesBytes() throws {
        try Self.checkRepointed(to: .unreadable)
    }

    static func checkRepointed(to kind: ProfileB) throws {
        let root = try Self.folder("repoint-\(kind.rawValue)")
        let dotfiles = root.appendingPathComponent("dotfiles", isDirectory: true)
        let config = root.appendingPathComponent("allinoneime/config.json")
        try fm.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        try fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let a = dotfiles.appendingPathComponent("a.json"), b = dotfiles.appendingPathComponent("b.json")
        try Self.profileA.write(to: a)
        try Self.profileB.write(to: b)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: a.path)
        try fm.setAttributes([.posixPermissions: kind == .readable ? 0o644 : 0o000], ofItemAtPath: b.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: b.path) }
        try fm.createSymbolicLink(at: config, withDestinationURL: a)
        let bBefore = Self.contentAndMode(b)

        var switched = false
        var threw: (any Error)?
        do {
            try AIConfig.patchingFile(at: config) { file in
                // Between the read (done: `file` is A's) and the write.
                try fm.removeItem(at: config)
                try fm.createSymbolicLink(at: config, withDestinationURL: b)
                switched = true
                file["typeOut"] = .bool(true)
            }
        } catch {
            threw = error
        }
        try #require(switched, "setup: the save never reached its change (\(String(describing: threw)))")

        let bAfter = Self.contentAndMode(b)
        #expect(bAfter.data == bBefore.data,
                "B (\(kind)) was written: it now holds \(String(decoding: bAfter.data ?? Data(), as: UTF8.self))")
        #expect(bAfter.mode == bBefore.mode, "B's mode went from \(Self.octal(bBefore.mode)) to \(Self.octal(bAfter.mode))")
        #expect(Self.isLink(config) && (try? fm.destinationOfSymbolicLink(atPath: config.path)) == b.path,
                "config.json is no longer the link to B: \(String(describing: try? fm.destinationOfSymbolicLink(atPath: config.path)))")
        let aNow = try? Data(contentsOf: a)
        if threw != nil {
            #expect(aNow == Self.profileA, "the save was refused, but A changed")
        } else {
            let object = Self.object(aNow)
            #expect(object?["typeOut"] as? Bool == true && object?["maxTokens"] as? Int == 1234,
                    "the save succeeded, but its change isn't in A, the file it read: \(String(decoding: aNow ?? Data(), as: UTF8.self))")
            #expect(Self.mode(a) == 0o644, "A, written as a linked file, is now \(Self.octal(Self.mode(a)))")
        }
        let names = (try? fm.contentsOfDirectory(atPath: dotfiles.path))?.sorted() ?? []
        #expect(names == ["a.json", "b.json"], "files left in the dotfiles folder: \(names)")
    }

    // MARK: - Chains of links

    /// `count` links in a chain, the first at `first`, the others in `folder` (each a relative link to the next), the last
    /// to `end`. The links, first to last.
    static func chain(_ count: Int, from first: URL, in folder: URL, to end: URL) throws -> [URL] {
        let links = [first] + (2...count).map { folder.appendingPathComponent("link-\($0).json") }
        for (index, link) in links.enumerated() {
            let next = index + 1 < links.count ? links[index + 1] : end
            if link == first {
                try fm.createSymbolicLink(at: link, withDestinationURL: next)
            } else {
                try fm.createSymbolicLink(atPath: link.path, withDestinationPath: next.lastPathComponent)
            }
        }
        return links
    }

    /// Where the chain of links ends.
    enum End: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// At a file that isn't there (a link to nothing: a write would make it).
        case missing
        /// At the user's config file.
        case file
        var testDescription: String { rawValue }
    }

    /// config.json is the first of 33 links (one more than the 32 followed); the write of the config is refused: it
    /// throws, every link is still the link it was, the end is as it was (still missing, or its bytes and mode as they
    /// were), and nothing was made in the chain's folder. (Fails today: after 32 links the write takes the 33rd link
    /// for the file and renames a new file over it: no error, the chain cut, a plain file in the middle of it.)
    @Test(arguments: End.allCases)
    func aChainOfMoreThan32LinksIsRefusedAndNoLinkReplaced(_ end: End) throws {
        let root = try Self.folder("hops-\(end.rawValue)")
        let folder = root.appendingPathComponent("chain", isDirectory: true)
        let config = root.appendingPathComponent("allinoneime/config.json")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let last = folder.appendingPathComponent("end.json")
        if end == .file {
            try Quality079ConfigWritersAcceptanceTests.userFile.write(to: last)
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: last.path)
        }
        let links = try Self.chain(33, from: config, in: folder, to: last)
        let destinations = links.map { try? fm.destinationOfSymbolicLink(atPath: $0.path) }
        let namesBefore = (try? fm.contentsOfDirectory(atPath: folder.path))?.sorted() ?? []

        var config2 = Config.default
        config2.typeOut = true
        #expect(throws: (any Error).self, "a config written through 33 links") { try config2.write(to: config) }

        let replaced = links.indices.filter { !Self.isLink(links[$0]) || (try? fm.destinationOfSymbolicLink(atPath: links[$0].path)) != destinations[$0] }
        #expect(replaced.isEmpty, "links replaced: \(replaced.map { "#\($0 + 1) \(links[$0].lastPathComponent)" })")
        switch end {
        case .missing:
            #expect(!Self.exists(last), "the file at the chain's end was made")
        case .file:
            #expect((try? Data(contentsOf: last)) == Quality079ConfigWritersAcceptanceTests.userFile, "the file at the chain's end was written")
            #expect(Self.mode(last) == 0o644, "the file at the chain's end is now \(Self.octal(Self.mode(last)))")
        }
        let namesAfter = (try? fm.contentsOfDirectory(atPath: folder.path))?.sorted() ?? []
        #expect(namesAfter == namesBefore, "the chain's folder changed: \(Set(namesAfter).symmetricDifference(namesBefore).sorted())")
    }

    /// A control (passes today): 32 links, as many as are followed, are followed: the config is written into the file
    /// at the chain's end (mode kept), every link stays. The limit is "more than 32", not "32".
    @Test func aChainOf32LinksIsFollowed() throws {
        let root = try Self.folder("hops-32")
        let folder = root.appendingPathComponent("chain", isDirectory: true)
        let config = root.appendingPathComponent("allinoneime/config.json")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let last = folder.appendingPathComponent("end.json")
        try Quality079ConfigWritersAcceptanceTests.userFile.write(to: last)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: last.path)
        let links = try Self.chain(32, from: config, in: folder, to: last)
        let destinations = links.map { try? fm.destinationOfSymbolicLink(atPath: $0.path) }

        _ = try Config.change(at: config) { $0.typeOut = true }

        #expect(links.indices.allSatisfy { Self.isLink(links[$0]) && (try? fm.destinationOfSymbolicLink(atPath: links[$0].path)) == destinations[$0] },
                "a link of the 32 was replaced")
        let object = Self.object(try? Data(contentsOf: last))
        #expect(object?["typeOut"] as? Bool == true && object?["maxTokens"] as? Int == 1234, "the change didn't reach the file at the end")
        #expect(Self.mode(last) == 0o644, "the file at the end is now \(Self.octal(Self.mode(last)))")
    }

    // MARK: - jargon.txt, user-managed too

    /// A control (passes today): jargon.txt is the user's (`Config.jargonURL`, a path they choose), so a link there is
    /// followed as config.json's is. Moved into their dotfiles and linked back, a list another Mac changed arrives in the
    /// dotfiles file, 0644 as it was, and the link stays.
    @Test func aLinkedJargonListStaysALinkAndItsFileGetsTheList() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-links-jargon")
        let b = ProbeMac("q079-ljB", in: world, drive: drive)
        b.jargon("bandwidth: time and attention\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("q079-ljA", in: world, drive: drive)
        a.sync(at: pt(2))
        let jargon = a.dir.appendingPathComponent("jargon.txt")
        try #require(a.jargonText.contains("bandwidth"), "setup: the list didn't arrive (\(a.jargonText))")

        let dotfiles = world.root.appendingPathComponent("dotfiles", isDirectory: true)
        try fm.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        let target = dotfiles.appendingPathComponent("jargon.txt")
        try fm.moveItem(at: jargon, to: target)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
        try fm.createSymbolicLink(at: jargon, withDestinationURL: target)

        b.jargon("bandwidth: time and attention\nleverage: a way in\n", at: pt(3))
        b.sync(at: pt(4))
        a.sync(at: pt(5))
        #expect(Self.isLink(jargon) && (try? fm.destinationOfSymbolicLink(atPath: jargon.path)) == target.path,
                "the link was replaced")
        let text = (try? String(contentsOf: target, encoding: .utf8)) ?? "<none>"
        #expect(text.contains("leverage"), "the new list didn't reach the dotfiles file: \(text)")
        #expect(Self.mode(target) == 0o644, "the dotfiles file is now \(Self.octal(Self.mode(target)))")
    }
}
#endif
