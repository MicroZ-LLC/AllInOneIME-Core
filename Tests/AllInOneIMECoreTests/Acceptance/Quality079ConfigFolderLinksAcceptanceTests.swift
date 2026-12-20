#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079ConfigFolderLinksAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    enum Layout: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case fileLinkThroughAFolderLink
        case configFolderIsALink
        var testDescription: String { rawValue }
    }

    @Test(arguments: Layout.allCases)
    func aFolderLinkSwitchedDuringASaveNeverGetsTheOtherProfilesBytes(_ layout: Layout) throws {
        try Self.checkSwitched(layout, to: .readable)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"),
          arguments: Layout.allCases)
    func aFolderLinkSwitchedDuringASaveToAnUnreadableProfileNeverGetsTheOtherProfilesBytes(_ layout: Layout) throws {
        try Self.checkSwitched(layout, to: .unreadable)
    }

    static func checkSwitched(_ layout: Layout, to profileB: Links.ProfileB) throws {
        let root = try Links.folder("folder-\(layout.rawValue)-\(profileB.rawValue)")
        let profiles = root.appendingPathComponent("dotfiles/profiles", isDirectory: true)
        let a = profiles.appendingPathComponent("a", isDirectory: true), b = profiles.appendingPathComponent("b", isDirectory: true)
        let fileA = a.appendingPathComponent("config.json"), fileB = b.appendingPathComponent("config.json")
        for folder in [a, b] { try Self.fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Links.profileA.write(to: fileA)
        try Links.profileB.write(to: fileB)
        try Self.fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileA.path)
        try Self.fm.setAttributes([.posixPermissions: profileB == .readable ? 0o644 : 0o000], ofItemAtPath: fileB.path)
        defer { try? Self.fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileB.path) }

        let switched: URL, config: URL
        switch layout {
        case .fileLinkThroughAFolderLink:
            switched = profiles.appendingPathComponent("current")
            try Self.fm.createSymbolicLink(atPath: switched.path, withDestinationPath: "a")
            config = root.appendingPathComponent("allinoneime/config.json")
            try Self.fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.fm.createSymbolicLink(at: config, withDestinationURL: switched.appendingPathComponent("config.json"))
        case .configFolderIsALink:
            switched = root.appendingPathComponent("allinoneime")
            try Self.fm.createSymbolicLink(at: switched, withDestinationURL: a)
            config = switched.appendingPathComponent("config.json")
        }
        let configLink = try? Self.fm.destinationOfSymbolicLink(atPath: config.path)
        try #require((try? Data(contentsOf: config)) == Links.profileA, "setup: config.json doesn't lead to profile A")
        let bBefore = Links.contentAndMode(fileB)

        var didSwitch = false
        var threw: (any Error)?
        do {
            try AIConfig.patchingFile(at: config) { file in
                try Self.fm.removeItem(at: switched)
                try Self.fm.createSymbolicLink(atPath: switched.path, withDestinationPath: layout == .fileLinkThroughAFolderLink ? "b" : b.path)
                didSwitch = true
                file["typeOut"] = .bool(true)
            }
        } catch {
            threw = error
        }
        try #require(didSwitch, "setup: the save never reached its change (\(String(describing: threw)))")

        let bAfter = Links.contentAndMode(fileB)
        #expect(bAfter.data == bBefore.data,
                "B (\(profileB)) was written: it now holds \(String(decoding: bAfter.data ?? Data(), as: UTF8.self))")
        #expect(bAfter.mode == bBefore.mode, "B's mode went from \(Links.octal(bBefore.mode)) to \(Links.octal(bAfter.mode))")
        let leadsTo = try? Self.fm.destinationOfSymbolicLink(atPath: switched.path)
        #expect(Links.isLink(switched) && (leadsTo == "b" || leadsTo == b.path),
                "the switched link no longer leads to B: \(String(describing: leadsTo))")
        if let configLink {
            #expect(Links.isLink(config) && (try? Self.fm.destinationOfSymbolicLink(atPath: config.path)) == configLink,
                    "config.json is no longer the link it was")
        }
        let aNow = try? Data(contentsOf: fileA)
        if threw != nil {
            #expect(aNow == Links.profileA, "the save was refused, but A changed")
            #expect(Links.mode(fileA) == 0o644, "the save was refused, but A is now \(Links.octal(Links.mode(fileA)))")
        } else {
            let object = Links.object(aNow)
            #expect(object?["typeOut"] as? Bool == true && object?["maxTokens"] as? Int == 1234,
                    "the save succeeded, but its change isn't in A, the file it read: \(String(decoding: aNow ?? Data(), as: UTF8.self))")
            let written = layout == .fileLinkThroughAFolderLink ? 0o644 : 0o600
            #expect(Links.mode(fileA) == written, "A, written, is \(Links.octal(Links.mode(fileA))), not \(Links.octal(written))")
        }
        for folder in [a, b] {
            let names = (try? Self.fm.contentsOfDirectory(atPath: folder.path))?.sorted() ?? []
            #expect(names == ["config.json"], "files left in profile \(folder.lastPathComponent)'s folder: \(names)")
        }
    }
}
#endif
