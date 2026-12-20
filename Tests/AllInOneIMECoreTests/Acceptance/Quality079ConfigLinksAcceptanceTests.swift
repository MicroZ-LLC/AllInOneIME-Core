#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079ConfigLinksAcceptanceTests {
    static var fm: FileManager { .default }
    var fm: FileManager { .default }

    static func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }
    static func isLink(_ url: URL) -> Bool { (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeSymbolicLink }
    static func exists(_ url: URL) -> Bool { (try? fm.attributesOfItem(atPath: url.path)) != nil }

    static func folder(_ name: String) throws -> URL {
        let url = TestScratch.temporary("aio-q079-links-\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        guard let real = realpath(url.path, nil) else { return url }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    static func contentAndMode(_ url: URL) -> (data: Data?, mode: Int?) {
        let before = mode(url)
        if let before, before & 0o400 == 0 { try? fm.setAttributes([.posixPermissions: before | 0o400], ofItemAtPath: url.path) }
        defer { if let before { try? fm.setAttributes([.posixPermissions: before], ofItemAtPath: url.path) } }
        return (try? Data(contentsOf: url), before)
    }

    static func object(_ data: Data?) -> [String: Any]? {
        data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    static let profileA = Quality079ConfigWritersAcceptanceTests.userFile
    static let profileB = Data("""
    {
      "maxTokens" : 4321,
      "provider" : "openai",
      "typeOut" : false
    }

    """.utf8)

    enum ProfileB: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readable, unreadable
        var testDescription: String { rawValue }
    }

    @Test func aLinkRepointedDuringASaveNeverGetsTheOtherProfilesBytes() throws {
        try Self.checkRepointed(to: .readable)
    }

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

    enum End: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case missing
        case file
        var testDescription: String { rawValue }
    }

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
