import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

struct LongConversationCostAcceptanceTests {
    static let messages = (1...227).flatMap { ["them: message number \($0)", "14:\(10 + $0 % 50)"] }
    static let most = Duration.milliseconds(400)

    @Test func aPanelLineAndTheTextOfALongConversationCostMilliseconds() {
        let front = FrontContext(app: "WeChat", source: .conversation(name: "Ann", messages: Self.messages))
        var chip = "", sent = ""
        let times = (0..<5).map { _ in
            Timing.cpuTime {
                chip = front.chip(InterfaceWords(language: "en"), limit: 4000)
                sent = front.text(limit: 4000)
            }
        }
        #expect((3950...4000).contains(sent.count) && sent.hasSuffix("them: message number 227\n14:37"), "\(sent.count)")
        #expect(chip.hasPrefix("WeChat: conversation, "), "\(chip)")
        print("LongConversationCost: \(times)")
        #expect(times.min() ?? .zero < Self.most, "\(times)")
    }
}
