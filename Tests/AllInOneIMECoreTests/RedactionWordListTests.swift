import Foundation
import Testing
@testable import AllInOneIMECore

struct RedactionWordListTests {
    static let source = "/usr/share/dict/web2"
    static var sourceIsHere: Bool { FileManager.default.fileExists(atPath: source) }

    @Test func theWordsAreInTheCore() {
        #expect(RedactionWords.english.count == 234_291)
        for word in ["aal", "aardvark", "telephone", "kitchen", "zyzzogeton"] {
            #expect(RedactionWords.english.contains(word), "\(word)")
        }
        #expect(!RedactionWords.english.contains("") && !RedactionWords.english.contains("ab"))
        #expect(!RedactionWords.english.contains("Kitchen") && !RedactionWords.english.contains("kitchenx"))
    }

    @Test func theResourceIsFound() throws {
        let url = try #require(CoreResources.url(forResource: "RedactionWords", withExtension: "txt"))
        #expect(url.lastPathComponent == "RedactionWords.txt")
        #expect(url.path.contains(CoreResources.bundleName))
        #expect(CoreResources.url(forResource: "NoSuchResource", withExtension: "txt") == nil)
    }

    @Test func theFileIsSortedAWordALine() {
        let words = RedactionWords.english.words
        #expect(words.count == RedactionWords.english.count)
        #expect(zip(words, words.dropFirst()).allSatisfy { $0.utf8.lexicographicallyPrecedes($1.utf8) })
        #expect(words.allSatisfy { $0.count >= 3 && $0.allSatisfy { $0.isASCII && ($0.isLowercase || $0 == "-") } })
    }

    @Test(.enabled(if: sourceIsHere)) func theWordsAreTheSystemsList() throws {
        let text = try String(contentsOfFile: Self.source, encoding: .utf8)
        var words = Set<String>()
        for line in text.split(separator: "\n") where line.count >= 3 { words.insert(line.lowercased()) }
        #expect(Set(RedactionWords.english.words) == words)
        #if os(macOS)
        let system = try String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8)
        #expect(system == text, "/usr/share/dict/words is web2")
        #endif
    }
}
