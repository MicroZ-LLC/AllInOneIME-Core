import Foundation
import Testing
@testable import AllInOneIMECore

struct Issue63Tests {
    final class AlwaysTooLongModel: AppleGuidedBackend, @unchecked Sendable {
        let availability: AppleModelAvailability = .available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["en", "zh"]

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            AsyncThrowingStream { $0.finish(throwing: AppleModelError.contextExceeded) }
        }

        func respond(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws -> String {
            throw AppleModelError.contextExceeded
        }
    }

    static func service(failingWith credentialError: AWSCredentialError) -> AIConfigService {
        AIConfigService(client: ChatClient(apple: AlwaysTooLongModel()), loadCredentials: { _ in throw credentialError },
                        loadKey: { _, _ in nil })
    }

    static func context() -> AIConfigPrompt.Context {
        var config = Config.default
        config.provider = .bedrock
        config.awsProfile = "default"
        return AIConfigPrompt.Context(config: config, offeredProviders: [.bedrock, .anthropic, .gemini, .openai, .apple])
    }

    static func tooLong(failingWith credentialError: AWSCredentialError) async throws -> AIConfigService.TooLong {
        do {
            _ = try await service(failingWith: credentialError).ask("candidates in a column", context: context())
        } catch let error as AIConfigService.TooLong {
            return error
        }
        Issue.record("the request didn't fail as too long")
        throw CancellationError()
    }

    static func line(_ error: any Error, language: String) -> String {
        UIText.$scopedLanguage.withValue(language) { UIText.describe(error) }
    }

    enum NotSetUp: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case profileNotFound
        case noCredentials
        var testDescription: String { rawValue }

        var error: AWSCredentialError {
            switch self {
            case .profileNotFound: return .profileNotFound("default")
            case .noCredentials: return .noCredentials(profile: "default")
            }
        }
    }

    @Test(arguments: NotSetUp.allCases)
    func bedrockWithoutAProfileIsNotSetUp(_ notSetUp: NotSetUp) async throws {
        let error = try await Self.tooLong(failingWith: notSetUp.error)
        #expect(error.provider == .bedrock)
        #expect(error.providerError as? AWSCredentialError == notSetUp.error)
        #expect(error.providerNotSetUp, "Bedrock with \(notSetUp.error) counted as having failed, not as not set up")
        #expect(Self.line(error, language: "en")
            == "Too long for Apple Intelligence on this Mac, and Amazon Bedrock isn't set up: try a shorter request, or set up Amazon Bedrock in Settings → AI")
        #expect(Self.line(error, language: "zh-Hans")
            == "这句话对本机的 Apple Intelligence 来说太长了，Amazon Bedrock 也还没设置好：请说得短一些，或者在设置 → AI 里设置好 Amazon Bedrock")
    }

    @Test func theIssuesCase() {
        #expect(AIConfigService.TooLong(provider: .bedrock, providerError: AWSCredentialError.profileNotFound("default")).providerNotSetUp)
        #expect(AIConfigService.TooLong(provider: .bedrock, providerError: AWSCredentialError.noCredentials(profile: "default")).providerNotSetUp)
    }

    @Test(arguments: [AWSCredentialError.ssoNotSignedIn(profile: "default"), .ssoExpired(profile: "default")])
    func anSSOSignInStillSaysWhatToRun(_ credentialError: AWSCredentialError) async throws {
        let error = try await Self.tooLong(failingWith: credentialError)
        #expect(error.provider == .bedrock && !error.providerNotSetUp)
        let line = Self.line(error, language: "en")
        #expect(line.hasPrefix("Too long for Apple Intelligence on this Mac, and Amazon Bedrock couldn't answer instead: "))
        #expect(line.contains("aws sso login --profile default"), "\(line)")
    }
}
