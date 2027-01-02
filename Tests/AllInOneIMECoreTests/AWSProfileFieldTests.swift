import Foundation
import Testing
@testable import AllInOneIMECore

struct AWSProfileFieldTests {
    @Test func theProfileSaysWhatItLacks() throws {
        let json = #"{"uiLanguage": "en", "provider": "bedrock", "awsProfile": "nobodys-profile"}"#
        let (service, _) = try ClipboardWindowsWordsTests().service(.windows, json)
        let field = try #require(service.document().field("bedrock.awsProfile"))
        let status = AWSCredentialResolver.shared.status(profile: "nobodys-profile")
        let line = status.line(language: UIText.language).replacingOccurrences(of: "~/.aws/", with: #"%USERPROFILE%\.aws\"#)
        #expect(field.status?.hasPrefix(line) == true, "\(field.status ?? "-")")
        #expect(field.value == .string("nobodys-profile"))
        #expect(field.choices?.first { $0.label == "nobodys-profile" } != nil)
    }
}
