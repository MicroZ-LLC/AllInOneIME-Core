// POSIX file modes and links (Platform/PrivateFiles.swift); Windows keeps its access-list write.
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// The cases of `writePrivate`, and of `writeFollowingLinks` (its opt-in to follow a link, for the files the user
/// manages), the acceptance suites (Quality079PrivateConfigFiles…, Quality079ConfigLinks…) don't reach: links that chain,
/// are relative or point to nothing, a link whose file's folder can't be written, hard links, a staging folder with a
/// link; a save refused when its link was re-pointed; what a credential's write does with a folder that is a link and a
/// file with a second name.
struct PrivateFilesTests {
    let files = SystemFileOps()
    let fm = FileManager.default

    func folder(_ name: String) throws -> URL {
        let url = TestScratch.temporary("aio-private-\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }

    @Test func aRelativeChainOfLinksStaysAndItsLastFileIsWritten() throws {
        let root = try folder("chain")
        let real = root.appendingPathComponent("dotfiles/config.json")
        try fm.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: real)
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
        let middle = root.appendingPathComponent("middle.json"), link = root.appendingPathComponent("link.json")
        try fm.createSymbolicLink(atPath: middle.path, withDestinationPath: "dotfiles/config.json")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "middle.json")
        try SystemFileOps.writeFollowingLinks(Data("new".utf8), to: link)
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == "middle.json")
        #expect(try fm.destinationOfSymbolicLink(atPath: middle.path) == "dotfiles/config.json")
        #expect(try String(contentsOf: real, encoding: .utf8) == "new")
        #expect(mode(real) == 0o640)
        #expect(try fm.contentsOfDirectory(atPath: real.deletingLastPathComponent().path) == ["config.json"], "a temporary file left")
    }

    @Test func aLinkToNothingMakesItsFilePrivate() throws {
        let root = try folder("dangling")
        let real = root.appendingPathComponent("real.json"), link = root.appendingPathComponent("link.json")
        try fm.createSymbolicLink(at: link, withDestinationURL: real)
        try SystemFileOps.writeFollowingLinks(Data("new".utf8), to: link)
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == real.path)
        #expect(try String(contentsOf: real, encoding: .utf8) == "new")
        #expect(mode(real) == 0o600)
    }

    @Test func aLinkWhoseFolderCantBeWrittenFailsAndStaysALink() throws {
        let root = try folder("readonly")
        let locked = root.appendingPathComponent("locked", isDirectory: true)
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        let real = locked.appendingPathComponent("config.json"), link = root.appendingPathComponent("link.json")
        try Data("old".utf8).write(to: real)
        try fm.createSymbolicLink(at: link, withDestinationURL: real)
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
        #expect(throws: CocoaError.self) { try SystemFileOps.writeFollowingLinks(Data("new".utf8), to: link) }
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == real.path)
        #expect(try String(contentsOf: real, encoding: .utf8) == "old")
    }

    @Test func aStagingFolderIsNotUsedForALinkedFile() throws {
        let root = try folder("staging")
        let real = root.appendingPathComponent("elsewhere/data.json"), link = root.appendingPathComponent("link.json")
        try fm.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: real)
        try fm.createSymbolicLink(at: link, withDestinationURL: real)
        let staging = root.appendingPathComponent("staging", isDirectory: true)
        try SystemFileOps.writeFollowingLinks(Data("new".utf8), to: link, stagingIn: staging)
        #expect(try String(contentsOf: real, encoding: .utf8) == "new")
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == real.path)
    }

    /// As Foundation's atomic write: the path gets a new file; another name of the old one keeps the old content.
    @Test func aHardLinkKeepsTheOldContent() throws {
        let root = try folder("hard")
        let file = root.appendingPathComponent("config.json"), other = root.appendingPathComponent("other.json")
        try Data("old".utf8).write(to: file)
        try fm.linkItem(at: file, to: other)
        try files.writePrivate(Data("new".utf8), to: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "new")
        #expect(try String(contentsOf: other, encoding: .utf8) == "old")
        #expect(mode(file) == 0o600)
    }

    /// A save bound to the file it read (`readFrom`, as `AIConfig.patchingFile` and a sync run's jargon list are): its link
    /// re-pointed meanwhile, the save is refused, and neither file changes; the link stays as it was re-pointed.
    @Test func aSaveWhoseLinkWasRepointedSinceItsReadIsRefused() throws {
        let root = try folder("repointed")
        let a = root.appendingPathComponent("a.txt"), b = root.appendingPathComponent("b.txt"), link = root.appendingPathComponent("link.txt")
        try Data("a".utf8).write(to: a)
        try Data("b".utf8).write(to: b)
        try fm.createSymbolicLink(at: link, withDestinationURL: a)
        let (read, source) = try SystemFileOps.readFollowingLinks(link)
        #expect(read == Data("a".utf8) && source.path == a.path)
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: b)
        #expect(throws: CocoaError.self) { try SystemFileOps.writeFollowingLinks(Data("a, changed".utf8), to: link, readFrom: source) }
        #expect(try String(contentsOf: a, encoding: .utf8) == "a")
        #expect(try String(contentsOf: b, encoding: .utf8) == "b")
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == b.path)
        // Not re-pointed: written into the file it read, the link kept.
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: a)
        try SystemFileOps.writeFollowingLinks(Data("a, changed".utf8), to: link, readFrom: source)
        #expect(try String(contentsOf: a, encoding: .utf8) == "a, changed")
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == a.path)
    }

    /// A credential's folder that is a link (the user's) is never followed to be narrowed: what it points to keeps its
    /// mode, and the file written in it is 0600 all the same.
    @Test func aCredentialFolderThatIsALinkIsLeftAsItIs() throws {
        let root = try folder("credential-folder-link")
        let real = root.appendingPathComponent("real", isDirectory: true), session = root.appendingPathComponent("session")
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: real.path)
        try fm.createSymbolicLink(at: session, withDestinationURL: real)
        try SystemFileOps.writeCredential(Data("key".utf8), to: session.appendingPathComponent("settings.json"))
        #expect(mode(real) == 0o755)
        #expect(try String(contentsOf: real.appendingPathComponent("settings.json"), encoding: .utf8) == "key")
        #expect(mode(real.appendingPathComponent("settings.json")) == 0o600)
    }

    /// A credential file that holds the same bytes but has a second name (a hard link elsewhere) is replaced, not narrowed
    /// in place: the other name keeps its mode. One with no other name is narrowed in place (the same file).
    @Test func aCredentialFileWithASecondNameIsReplacedNotNarrowed() throws {
        let root = try folder("credential-hard-link")
        let file = root.appendingPathComponent("settings.json"), other = root.appendingPathComponent("other.json")
        try Data("key".utf8).write(to: file)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try fm.linkItem(at: file, to: other)
        try SystemFileOps.writeCredential(Data("key".utf8), to: file)
        #expect(mode(file) == 0o600 && mode(other) == 0o644)
        let number = { (url: URL) in (try? fm.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int }
        #expect(number(file) != number(other), "the shared file was narrowed in place")
        try fm.removeItem(at: other)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let before = number(file)
        try SystemFileOps.writeCredential(Data("key".utf8), to: file)
        #expect(mode(file) == 0o600 && number(file) == before, "the file was written again, not narrowed in place")
    }

    @Test func aPrivateFolderIsMadeOnlyAtItsLeaf() throws {
        let root = try folder("leaf")
        let leaf = root.appendingPathComponent("a/b/allinoneime", isDirectory: true)
        try SystemFileOps.createPrivateFolder(at: leaf)
        #expect(mode(leaf) == 0o700)
        let plain = root.appendingPathComponent("plain", isDirectory: true)
        try fm.createDirectory(at: plain, withIntermediateDirectories: true)
        #expect(mode(leaf.deletingLastPathComponent()) == mode(plain), "a parent got the leaf's mode")
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: leaf.path)
        try SystemFileOps.createPrivateFolder(at: leaf)
        #expect(mode(leaf) == 0o755)
    }
}
#endif
