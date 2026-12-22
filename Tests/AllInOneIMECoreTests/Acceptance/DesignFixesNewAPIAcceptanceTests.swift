import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct DesignFixesNewAPIAcceptanceTests {
    static let windows: [(lines: [Int], current: Int, first: Int, shown: Range<Int>)] = [
        ([1, 1, 1, 1, 1], 1, 0, 0..<5),
        ([1, 1, 1, 1, 1], 4, 0, 0..<5),
        ([1, 1, 1, 1, 1], 4, 3, 0..<5),
        ([2, 2, 2, 2, 2], 1, 0, 0..<2),
        ([2, 1, 1, 1, 2], 1, 0, 0..<4),
        ([2, 2, 2, 2, 2], 2, 0, 1..<3),
        ([2, 2, 2, 2, 2], 2, 1, 1..<3),
        ([2, 2, 2, 2, 2], 1, 1, 1..<3),
        ([2, 2, 2, 2, 2], 0, 1, 0..<2),
        ([2, 2, 2, 2, 2], 4, 0, 3..<5),
        ([3, 3, 3, 3, 3], 1, 0, 0..<2),
        ([3, 3, 3], 2, 0, 1..<3),
        ([6, 1, 1], 0, 0, 0..<2),
        ([2, 2, 2], 2, 2, 1..<3),
        ([1, 3, 1, 1, 2], 4, 0, 2..<5),
        ([2], 0, 0, 0..<1),
    ]

    @Test(arguments: windows.indices)
    func theWindowOfWholePagesMovesOnlyAsFarAsNeeded(_ index: Int) {
        let window = Self.windows[index]
        let shown = CandidateLayout.visiblePages(lines: window.lines, current: window.current, from: window.first, limit: 5)
        #expect(shown == window.shown, "lines \(window.lines), current \(window.current), from \(window.first)")
    }

    @Test(arguments: [("zh-Hans", "中文打法：全拼 · 下载失败，先用英文", "重试", "更改"),
                      ("en", "Chinese: Full pinyin · Download failed, English still works", "Try Again", "Change")])
    func aFailedDownloadKeepsTheWayOfTypingAndChange(_ language: String, _ text: String, _ retry: String, _ change: String) {
        let typing = ChineseTyping(scheme: .full, characters: .simplified)
        let line = ChineseStartLine.make(.chosen(typing), pack: .failed("The network is offline"), language: language)
        #expect(line?.text == text && line?.spoken == text)
        #expect(line?.action == .retry && line?.actionTitle == retry && line?.changeTitle == change)
        #expect(line?.help == "The network is offline")
    }
}
