#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum Quality079MadeScript {
    static let appVersion = "0.8.2"
    static let files = ["idea.json", "main.js", "plugin.json"]
    static let idea = ScriptIdea(wish: "q079 wish: shout it", typed: "q079 typed", wanted: "Q079 TYPED")

    static let earlierManifest = Data("""
        {
          "name": "shout", "version": "1.0.0", "type": "script", "script": "main.js",
          "title": {"en": "Shout", "zh": "大写"}, "description": {"en": "Shout", "zh": "大写"}, "icon": "textformat"
        }
        """.utf8)
    static let earlierScript = Data("function run(input) { return 'q079 earlier'; }".utf8)
    static let earlierIdea = Data("""
        {
          "wish": "q079 wish: shout it",
          "typed": "q079 typed",
          "wanted": "Q079 TYPED"
        }
        """.utf8)
    static let earlier = ["plugin.json": earlierManifest, "main.js": earlierScript, "idea.json": earlierIdea]

    static func draft(_ body: String = "return 'q079 now';") throws -> ScriptDraft {
        guard case let .draft(draft) = try ScriptAnswer.read(MadeScript.answer(body), typesLatin: true) else {
            throw CocoaError(.coderInvalidValue)
        }
        return draft
    }

    static func store(in folder: URL) -> MadeScripts { MadeScripts(directory: folder, appVersion: appVersion) }

    static func completeEarlier(in folder: URL) throws {
        let plugin = folder.appendingPathComponent("shout", isDirectory: true)
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        for (name, data) in earlier {
            let url = plugin.appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            try data.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        }
    }

    static func change(in folder: URL) throws {
        let store = store(in: folder)
        let plugin = try #require(PluginStore.load(from: folder, appVersion: appVersion).plugins.first, "setup: no earlier plugin")
        try store.replace(try #require(store.made(plugin), "setup: the earlier plugin isn't a made one"), with: try draft())
    }
}

struct Quality079PrivateMadeScriptsAcceptanceTests {
    typealias Writers = Quality079PrivateWritersAcceptanceTests
    var fm: FileManager { .default }

    func expectPrivatePlugin(in folder: URL, version: String, _ when: String) throws {
        let plugin = folder.appendingPathComponent("shout", isDirectory: true)
        #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["shout"], "\(when): something else is left beside the plugin")
        #expect(try fm.contentsOfDirectory(atPath: plugin.path).sorted() == Quality079MadeScript.files, "\(when)")
        for name in Quality079MadeScript.files {
            let url = plugin.appendingPathComponent(name)
            #expect(Writers.type(url) == .typeRegular, "\(when): \(name) isn't a plain file")
            #expect(Writers.mode(url) == 0o600, "\(when): \(name) is \(Writers.octal(Writers.mode(url)))")
        }
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(contentsOf: plugin.appendingPathComponent("plugin.json")))
        #expect(manifest.name == "shout" && manifest.version == version, "\(when)")
        #expect(try String(contentsOf: plugin.appendingPathComponent("main.js"), encoding: .utf8).contains("q079 now"), "\(when)")
        let idea = try JSONDecoder().decode(ScriptIdea.self, from: Data(contentsOf: plugin.appendingPathComponent("idea.json")))
        #expect(idea == Quality079MadeScript.idea, "\(when)")
    }

    @Test func anInstalledScriptsThreeFilesAreTheUsersOnly() throws {
        let place = try Writers.place("made-installed")
        try Quality079MadeScript.store(in: place.folder).install(try Quality079MadeScript.draft(), idea: Quality079MadeScript.idea)
        try expectPrivatePlugin(in: place.folder, version: "1.0.0", "installed")
    }

    @Test func aChangedScriptsThreeFilesAreTheUsersOnly() throws {
        let place = try Writers.place("made-changed")
        try Quality079MadeScript.store(in: place.folder)
            .install(try Quality079MadeScript.draft("return 'first';"), idea: Quality079MadeScript.idea)
        try Quality079MadeScript.change(in: place.folder)
        try expectPrivatePlugin(in: place.folder, version: "1.0.1", "changed")
    }

    @Test func aChangeOfAScriptOthersCouldReadMakesItsThreeFilesTheUsersOnly() throws {
        let place = try Writers.place("made-readable")
        try Quality079MadeScript.completeEarlier(in: place.folder)
        try Quality079MadeScript.change(in: place.folder)
        try expectPrivatePlugin(in: place.folder, version: "1.0.1", "changed from 0644")
    }

    @Test func aChangeReplacesTheThreeFilesLinksNotTheirTargets() throws {
        let place = try Writers.place("made-links")
        let plugin = place.folder.appendingPathComponent("shout", isDirectory: true)
        try fm.createDirectory(at: plugin, withIntermediateDirectories: true)
        for (name, data) in Quality079MadeScript.earlier {
            let target = place.elsewhere.appendingPathComponent(name)
            try data.write(to: target)
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
            try fm.createSymbolicLink(at: plugin.appendingPathComponent(name), withDestinationURL: target)
        }
        try Quality079MadeScript.change(in: place.folder)
        try expectPrivatePlugin(in: place.folder, version: "1.0.1", "changed from links")
        #expect(try fm.contentsOfDirectory(atPath: place.elsewhere.path).sorted() == Quality079MadeScript.files)
        for (name, data) in Quality079MadeScript.earlier {
            let target = place.elsewhere.appendingPathComponent(name)
            #expect(try Data(contentsOf: target) == data, "\(name): the link's target was written")
            #expect(Writers.mode(target) == 0o644, "\(name): the link's target is now \(Writers.octal(Writers.mode(target)))")
        }
    }

    @Test func aLinkLeftWhereTheFolderIsMadeIsNotFollowed() throws {
        let place = try Writers.place("made-leftover")
        try fm.createSymbolicLink(at: place.folder.appendingPathComponent("shout.tmp"), withDestinationURL: place.elsewhere)
        try Quality079MadeScript.store(in: place.folder).install(try Quality079MadeScript.draft(), idea: Quality079MadeScript.idea)
        try expectPrivatePlugin(in: place.folder, version: "1.0.0", "installed over a leftover link")
        #expect(try fm.contentsOfDirectory(atPath: place.elsewhere.path).isEmpty, "the script was written through the link")
    }

    @Test func aTriedScriptsFilesAreTheUsersOnly() async throws {
        let place = try Writers.place("made-tried")
        let program = place.scratch.appendingPathComponent("run")
        try Data("#!/bin/sh\ncat > /dev/null\nls -ln \"$2\"\n".utf8).write(to: program)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let listing = try await ScriptMaker.trial(try Quality079MadeScript.draft(), input: "q079", executable: program.path)
        let files = listing.components(separatedBy: "\n").filter { $0.hasSuffix(".js") || $0.hasSuffix(".json") }
        #expect(files.count == 2, "setup: not the tried script's files: \(listing)")
        for file in files { #expect(file.hasPrefix("-rw-------"), "\(file)") }
    }
}
#endif
