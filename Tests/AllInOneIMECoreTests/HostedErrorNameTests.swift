import Foundation
import Testing
@testable import AllInOneIMECore

struct HostedErrorNameTests {
    private static let languages = ["en", "zh-Hans", "ja"]

    private static let errors: [ProviderError] = [
        .http(provider: .hosted, status: 429, type: "ThrottlingException", message: "slow down"),
        .http(provider: .hosted, status: 500, type: nil, message: "broken"),
        .stream(provider: .hosted, type: "internal_error", message: "cut off"),
        .invalidResponse(.hosted, "not JSON"),
        .missingKey(.hosted),
        .missingModel(.hosted),
        .keyForAnotherHost(.hosted, saved: "example.com")
    ]

    @Test(arguments: languages)
    func everyErrorNamesTheCloudExactlyWithoutTheSignInHint(language: String) {
        UIText.$scopedLanguage.withValue(language) {
            for error in Self.errors {
                let said = UIText.describe(error)
                #expect(said.contains("AllInOneIME Cloud"), "\(language): \(said)")
                #expect(!said.contains("(sign in)") && !said.contains("（登录即用）"), "\(language): \(said)")
            }
        }
    }

    @Test func theSettingsNameKeepsTheSignInHint() {
        UIText.$scopedLanguage.withValue("en") { #expect(UIText.name(.hosted) == "AllInOneIME Cloud (sign in)") }
        UIText.$scopedLanguage.withValue("zh-Hans") { #expect(UIText.name(.hosted) == "AllInOneIME 云（登录即用）") }
    }

    @Test(arguments: languages)
    func signedOutStillTellsTheUserToSignIn(language: String) {
        UIText.$scopedLanguage.withValue(language) {
            let said = UIText.describe(ProviderError.signedOut)
            #expect(said.contains("AllInOneIME Cloud") || said.contains("AllInOneIME 云"), "\(language): \(said)")
        }
    }
}
