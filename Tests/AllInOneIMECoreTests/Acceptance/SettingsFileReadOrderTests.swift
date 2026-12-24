import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SettingsFileReadOrderTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("fileread-order-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    private func put(_ config: Config, at url: URL, age: TimeInterval) throws {
        try config.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
    }

    @Test func anOlderReadArrivingAfterANewerOneIsDropped() throws {
        let url = tempURL()
        var c1 = Config.default
        c1.voiceInput = false
        try put(c1, at: url, age: 300)
        let store = SettingsStore(configURL: url, persists: true)
        let d1 = store.fileDate

        var c2 = c1
        c2.voiceInput = true
        try put(c2, at: url, age: 200)
        let older = try #require(SettingsStore.FileRead(url, since: d1))

        var c3 = c1
        c3.voiceInput = false
        c3.rememberQuestions = !c1.rememberQuestions
        try put(c3, at: url, age: 100)
        let newer = try #require(SettingsStore.FileRead(url, since: d1))

        #expect(store.reloadIfChanged(newer))
        #expect(store.config == c3)
        let dateAfterNewer = store.fileDate

        let took = store.reloadIfChanged(older)
        #expect(!took, "the read of the older file replaced the newer one")
        #expect(store.config == c3, "the older read's config is shown")
        #expect(store.fileDate == dateAfterNewer)
    }

    @Test func aReadStartedBeforeASaveDoesNotUndoTheSave() throws {
        let url = tempURL()
        var c1 = Config.default
        c1.voiceInput = false
        c1.rememberQuestions = false
        try put(c1, at: url, age: 300)
        let store = SettingsStore(configURL: url, persists: true)

        var external = c1
        external.voiceInput = true
        try put(external, at: url, age: 200)
        let read = try #require(SettingsStore.FileRead(url, since: store.fileDate))

        store.config.rememberQuestions = true
        store.save()
        #expect(store.canSave)
        let saved = store.config
        #expect(saved.rememberQuestions)
        let dateAfterSave = store.fileDate

        let took = store.reloadIfChanged(read)
        #expect(!took, "the stale read was taken after a save")
        #expect(store.config == saved, "the switch just saved is shown as it was before")
        #expect(store.config.rememberQuestions)
        #expect(store.fileDate == dateAfterSave)
    }
}
