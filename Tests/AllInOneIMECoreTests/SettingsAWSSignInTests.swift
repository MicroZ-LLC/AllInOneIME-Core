import AllInOneIMETestSupport
import Foundation
import Testing

@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsAWSSignInTests {
    private func fields(_ openInTerminal: (@Sendable ([String]) -> String?)?) throws -> (fields: [SettingsSchema.Field], schema: SettingsSchema) {
        let home = TestScratch.temporary("settings-aws-\(UUID().uuidString)", isDirectory: true)
        let aws = home.appendingPathComponent(".aws", isDirectory: true)
        try FileManager.default.createDirectory(at: aws, withIntermediateDirectories: true)
        let text = """
            [profile my work]
            sso_session = mine
            sso_account_id = 123456789012
            sso_role_name = Dev
            [sso-session mine]
            sso_region = us-east-1
            sso_start_url = https://example.awsapps.com/start
            """
        let files = AWSFileLocations(
            config: aws.appendingPathComponent("config"), credentials: aws.appendingPathComponent("credentials"),
            ssoCache: aws.appendingPathComponent("sso/cache", isDirectory: true), home: home)
        try Data(text.utf8).write(to: files.config)
        let config = home.appendingPathComponent("config.json")
        try Data(#"{"uiLanguage": "en", "awsProfile": "my work"}"#.utf8).write(to: config)
        var schema = SettingsSchema(
            store: SettingsStore(configURL: config), platform: .windows, keySource: { _ in .none }, tests: [:], libraryEntries: nil,
            library: PluginLibrary(directory: home.appendingPathComponent("plugins", isDirectory: true)))
        schema.openInTerminal = openInTerminal
        var fields: [SettingsSchema.Field] = []
        UIText.$scopedLanguage.withValue("en") {
            schema.awsProfileField(&fields, aws: AWSCredentialResolver(context: AWSCredentialContext(files: files)))
        }
        return (fields, schema)
    }

    @Test func aProfileNotSignedInHasAButtonThatSignsIn() throws {
        let opened = Locked(initialState: [[String]]())
        let (fields, schema) = try fields { arguments in
            opened.withLock { $0.append(arguments) }
            return nil
        }
        let button = try #require(fields.first { $0.id == "bedrock.awsSignIn" })
        #expect(button.help == "aws sso login --profile 'my work'" && button.actions == [SettingsAction.openInTerminal])
        let handler = try #require(schema.handlers[button.id])
        #expect(SettingsRig.problem(handler(SettingsAction(field: button.id, name: SettingsAction.openInTerminal))) == nil)
        #expect(opened.withLock { $0 } == [["aws", "sso", "login", "--profile", "my work"]])
        #expect(SettingsRig.problem(handler(SettingsAction(field: button.id, name: "other"))) != nil)
        #expect(opened.withLock { $0 }.count == 1)
    }

    @Test func whatStoppedTheTerminalIsSaid() throws {
        let (_, schema) = try fields { _ in "No terminal" }
        let handler = try #require(schema.handlers["bedrock.awsSignIn"])
        let problem = SettingsRig.problem(handler(SettingsAction(field: "bedrock.awsSignIn", name: SettingsAction.openInTerminal)))
        #expect(problem?.message == "No terminal")
    }

    @Test func withoutATerminalThereIsNoButton() throws {
        #expect(try fields(nil).fields.map(\.id) == ["bedrock.awsProfile"])
    }
}
