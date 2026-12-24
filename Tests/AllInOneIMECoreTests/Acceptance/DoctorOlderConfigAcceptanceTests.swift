import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Doctor: an older config file's voiceInput")
struct DoctorOlderConfigAcceptanceTests {
    private func facts(fileAlsoHolds extra: [String: Any]) throws -> Doctor.Facts {
        var facts = Doc.healthy
        let data = try #require(facts.configData)
        var file = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        file["voiceInputOn"] = nil
        file.merge(extra) { $1 }
        let older = try JSONSerialization.data(withJSONObject: file, options: .sortedKeys)
        facts.configData = older
        facts.config = try JSONDecoder().decode(Config.self, from: older)
        return facts
    }

    @Test(arguments: [false, true])
    func anOlderFilesVoiceInputShowsNoProblemAboutUnknownKeys(_ chinese: Bool) throws {
        let facts = try facts(fileAlsoHolds: ["voiceInput": true])
        let config = Doc.findings(facts, .config, chinese: chinese)
        #expect(config.map(\.status) == [.ok], "\(config.map { $0.text(chinese: chinese) })")
        let all = Doctor.findings(facts, chinese: chinese)
        let naming = all.filter { $0.text(chinese: chinese).contains("voiceInput") }
        #expect(naming.isEmpty, "\(naming.map { $0.text(chinese: chinese) })")
        #expect(all.allSatisfy { $0.status == .ok }, "\(all.filter { $0.status != .ok }.map { $0.text(chinese: chinese) })")
    }

    @Test func aKeyNoVersionKnowsBesideItIsStillToldAlone() throws {
        let facts = try facts(fileAlsoHolds: ["voiceInput": true, "futureSetting": 1])
        let config = Doc.findings(facts, .config)
        #expect(config.map(\.status) == [.warning])
        let text = config.map { $0.text(chinese: false) }.joined(separator: "\n")
        #expect(text.contains("futureSetting") && !text.contains("voiceInput"), "\(text)")
    }

    @Test func voiceStaysOffForAnOlderFile() throws {
        var facts = try facts(fileAlsoHolds: ["voiceInput": true])
        #expect(facts.config?.voiceInput == false)
        facts.microphone = .denied
        let permissions = Doc.findings(facts, .permissions)
        #expect(!permissions.contains { $0.fix == .openPrivacy(.microphone) })
        #expect(permissions.allSatisfy { $0.status == .ok }, "\(permissions.map { $0.text(chinese: false) })")
        var on = try self.facts(fileAlsoHolds: ["voiceInput": true, "voiceInputOn": true])
        on.microphone = .denied
        #expect(Doc.findings(on, .permissions).contains { $0.status == .problem && $0.fix == .openPrivacy(.microphone) })
        #expect(Doc.findings(on, .config).map(\.status) == [.ok])
    }
}
