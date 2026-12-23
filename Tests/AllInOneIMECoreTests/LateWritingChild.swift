import AllInOneIMETestSupport
import Foundation
import Testing

struct LateWritingChild: Sendable {
    static let moreThanAPipeHolds = 200_000

    private static let script = """
        (n=0; while [ ! -e "$2" ] && [ $n -lt 1000 ]; do sleep 0.05; n=$((n+1)); done
        dd if=/dev/zero bs=\(moreThanAPipeHolds) count=1 2>/dev/null && echo ok > "$1") &
        echo done
        """

    private let marker = NSTemporaryDirectory() + "late-output-\(UUID().uuidString)"
    private var go: String { marker + ".go" }

    var argv: [String] { ["sh", "-c", Self.script, "sh", marker, go] }

    private var wroteEverything: Bool { FileManager.default.fileExists(atPath: marker) }

    func expectAllItWritesIsRead(sourceLocation: SourceLocation = #_sourceLocation) async {
        #expect(!wroteEverything, "the child wrote before it was told to, so the test proves nothing", sourceLocation: sourceLocation)
        #expect(FileManager.default.createFile(atPath: go, contents: Data()), "the child was never told to write", sourceLocation: sourceLocation)
        #expect(await Timing.eventually(within: 30) { wroteEverything },
                "nobody read what the background child wrote after its parent ended", sourceLocation: sourceLocation)
    }

    func remove() {
        for file in [marker, go] { try? FileManager.default.removeItem(atPath: file) }
    }
}
