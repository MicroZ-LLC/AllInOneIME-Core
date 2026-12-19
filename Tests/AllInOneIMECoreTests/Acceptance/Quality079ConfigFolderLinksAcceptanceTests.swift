// POSIX links and file modes only (see Quality079PrivateConfigFilesAcceptanceTests).
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, round 3, finding "Switching a directory symlink can overwrite another profile"
/// (Platform/PrivateFiles.swift:53): a save of config.json (`AIConfig.patchingFile`) binds its write to the file it read
/// by the path it resolved, a string. When a FOLDER on that path is a link, re-pointing that folder between the read and
/// the write leaves the string as it was, so the check passes and the save writes profile A's patched settings into
/// profile B. A dotfiles setup of profiles is just that: `profiles/current` a link to the profile in use, switched by a
/// tool (`ln -sfn b current`), and config.json a link to `profiles/current/config.json`; or the whole config folder a
/// link to the profile's folder.
///
/// Decided (round 2, Quality079ConfigLinksAcceptanceTests, kept): a save writes where its bytes came from, or is refused
/// when a link was re-pointed meanwhile: one file's bytes never go into another. A folder link is a link: the rule is
/// the same whichever link on the path is switched. The seam is the same: `patchingFile`'s `change`, which runs after
/// the read and before the write; the test switches the folder link from inside it.
struct Quality079ConfigFolderLinksAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    /// Where the folder link that is switched is.
    enum Layout: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// config.json is a link to `dotfiles/profiles/current/config.json`, and `current` a link to the profile's folder
        /// (`a`, switched to `b`): the review's case.
        case fileLinkThroughAFolderLink
        /// The config folder itself is a link to the profile's folder, config.json a plain file in it.
        case configFolderIsALink
        var testDescription: String { rawValue }
    }

    /// A save (`patchingFile`, `typeOut` set) reads profile A; before its write the folder link is switched to profile B.
    /// After it: B keeps its bytes and its mode; the switched link still leads to B (the save never switches it back);
    /// config.json, when a link, is still that link; nothing is left in either profile's folder but its config.json; and
    /// A is either untouched (the save refused: it threw) or holds the save's change and the rest of A (bound to A), with
    /// the mode its write gives it (a linked file keeps its 0644; a config.json that isn't a link is the user's, 0600).
    /// (Fails today: the bound is the path string `…/current/config.json` or `…/allinoneime/config.json`, the same before
    /// and after the switch, so the save goes into B: B holds A's settings, `maxTokens` 1234 and `typeOut` true, its own
    /// `maxTokens` 4321 and `provider` gone; a 000 B is written too.)
    @Test(arguments: Layout.allCases)
    func aFolderLinkSwitchedDuringASaveNeverGetsTheOtherProfilesBytes(_ layout: Layout) throws {
        try Self.checkSwitched(layout, to: .readable)
    }

    /// The same with a B this process can't read (000): the save could never have read B, and still B mustn't get A's
    /// bytes. (Fails today as above: B, 000, holds A's patched bytes.) Skipped, visibly, for root.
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

        // The link that is switched (to a profile's folder, by its name: `ln -sfn b current`), and config.json.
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
                // Between the read (done: `file` is A's) and the write: the profile switched.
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
