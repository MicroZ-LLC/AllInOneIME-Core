import Foundation
import Testing

@testable import AllInOneIMECore

struct TrialTests {
    private func file(_ config: Config) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
    }

    @Test func offByDefaultAndNotInTheFile() throws {
        for config in [Config.default, .fresh, try JSONDecoder().decode(Config.self, from: Data("{}".utf8))] {
            #expect(config.trials.isEmpty)
            #expect(Trial.allCases.allSatisfy { !config.tries($0) })
            #expect(try file(config)["trials"] == nil)
        }
    }

    @Test(arguments: Trial.allCases) func turnsOnAloneAndLeavesNothingWhenOffAgain(_ trial: Trial) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trials-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Config.default.write(to: url)
        let before = try Data(contentsOf: url)
        let on = try Config.change(at: url) { $0.setTrial(trial, on: true) }
        #expect(on.trials == [trial])
        #expect(try Config.load(from: url).trials == [trial])
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(saved?["trials"] as? [String] == [trial.rawValue])
        try Config.change(at: url) { $0.setTrial(trial, on: false) }
        let after = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary
        #expect(after == (try JSONSerialization.jsonObject(with: before) as? NSDictionary))
    }

    @Test func namesItDoesNotKnowAndWrongKindsAreOff() throws {
        for json in [#"{"trials": ["later", "pinyinOffer"]}"#, #"{"trials": true}"#, #"{"trials": [1]}"#] {
            let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
            #expect(config.trials == (json.contains("pinyinOffer") ? [.pinyinOffer] : []))
        }
    }

    @Test func staysOnThisMac() {
        var config = Config.default
        config.setTrial(.reselect, on: true)
        #expect(ICloudSync.neverSynced.contains("trials"))
        #expect(ICloudSync.values(of: config, in: Set(ICloudSync.Category.allCases))["trials"] == nil)
    }
}
