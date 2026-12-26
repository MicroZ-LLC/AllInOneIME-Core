import Foundation
import Testing
@testable import AllInOneIMECore

struct LostConnectionWordingTests {
    @Test func aConnectionLostMidwayIsNotNoNetwork() {
        let lost = URLError(.networkConnectionLost), offline = URLError(.notConnectedToInternet)
        let (english, chinese) = (UIText.$scopedLanguage.withValue("en") { UIText.describe(lost) }, UIText.chineseDescription(lost))
        #expect(english == "The connection was lost before the answer finished: try again")
        #expect(chinese == "连接中断，结果没有收完：请再试一次")
        #expect(UIText.$scopedLanguage.withValue("en") { UIText.describe(offline) } == "No network connection")
        #expect(UIText.chineseDescription(offline) == "网络连接失败")
        #expect(AWSCredentialResolver.describe(lost) == "the connection was lost")
        #expect(AWSCredentialResolver.describe(offline) == "no network connection")
    }
}
