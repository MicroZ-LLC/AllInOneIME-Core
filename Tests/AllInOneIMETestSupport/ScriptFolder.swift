import Foundation
import AllInOneIMECore

public final class ScriptFolder {
    public let url: URL

    public init() {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("extensions-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        #if os(Windows)
        url = made
        #else
        url = URL(fileURLWithPath: realpath(made.path, nil).map { defer { free($0) }; return String(cString: $0) } ?? made.path,
                  isDirectory: true)
        #endif
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    public func add(_ name: String, _ text: String, executable: Bool = true) -> URL {
        let file = url.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: file)
        try? FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: file.path)
        return file
    }

    public var folder: ExtensionStore.Folder { ExtensionStore.Folder(path: url.path, found: false) }

    public func load(cache: ExtensionCache = ExtensionCache()) -> ExtensionIndex { ExtensionStore.load([folder], cache: cache) }
}

public func script(_ extra: [String] = [], prefix: String = "allinoneime", _ body: String = "echo hi") -> String {
    (["#!/bin/bash", "# @\(prefix).schemaVersion 1"] + extra.map { "# @\(prefix).\($0)" } + [body]).joined(separator: "\n") + "\n"
}

public func raycast(title: String = "Test", mode: String = "compact", _ extra: [String] = [], _ body: String = "echo hi") -> String {
    script(["title \(title)", "mode \(mode)"] + extra, prefix: "raycast", body)
}
