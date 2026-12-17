// POSIX file modes and links (Platform/PrivateFiles.swift); Windows keeps its access-list write.
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// The cases of `writePrivate` the acceptance suites (Quality079PrivateConfigFiles…) don't reach: links that chain, are
/// relative or point to nothing, a link whose file's folder can't be written, hard links, a staging folder with a link.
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
        try files.writePrivate(Data("new".utf8), to: link)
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
        try files.writePrivate(Data("new".utf8), to: link)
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
        #expect(throws: CocoaError.self) { try files.writePrivate(Data("new".utf8), to: link) }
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
        try files.writePrivate(Data("new".utf8), to: link, stagingIn: staging)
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
