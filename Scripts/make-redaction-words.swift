#!/usr/bin/env swift

import CryptoKit
import Foundation

let source = "/usr/share/dict/web2"
let pinnedSHA256 = "be41ad97963bf8dabedd5871d5d691596175269d540956b0f9965a885c2bbab9"
let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Sources/AllInOneIMECore/Resources/RedactionWords.txt")

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-redaction-words: \(message)\n".utf8))
    exit(1)
}

guard let data = FileManager.default.contents(atPath: source) else { fail("can't read \(source)") }
let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
guard digest == pinnedSHA256 else { fail("\(source) isn't the pinned copy (SHA-256 \(digest), not \(pinnedSHA256))") }

let text = String(decoding: data, as: UTF8.self)
let words = Set(text.split(separator: "\n").filter { $0.count >= 3 }.map { $0.lowercased() })
    .sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
for word in words where !word.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) {
    fail("unexpected word: \(word.debugDescription)")
}

do {
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(words.map { $0 + "\n" }.joined().utf8).write(to: output, options: .atomic)
} catch {
    fail("can't write \(output.path): \(error)")
}
print("make-redaction-words: \(words.count) words from \(source) in \(output.path)")
