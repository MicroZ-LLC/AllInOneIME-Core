import Foundation
import Testing
@testable import AllInOneIMECore

private func ticket(of effect: PluginStage.Effect) -> Int? {
    switch effect {
    case let .run(_, ticket: ticket): return ticket
    case let .runAfter(_, _, ticket: ticket): return ticket
    case .none, .cancel: return nil
    }
}

private func runs(_ effect: PluginStage.Effect) -> Bool { ticket(of: effect) != nil }

private func offlineStage() throws -> PluginStage {
    PluginStage(try LibPage.installedItem("calc"))
}

private func onlineStage() throws -> PluginStage {
    PluginStage(try LibPage.installedItem("stock", hosts: ["query1.finance.yahoo.com"]))
}

@Suite("PluginLibraryPage079: stage")
struct PluginLibraryPage079StageAcceptanceTests {
    @Test("a plugin not installed is a demo, whatever its type", arguments: ["script", "prompt", "link"])
    func demo(type: String) throws {
        var stage = PluginStage(try LibPage.availableItem(type: type))
        #expect(stage.mode == .demo)
        let typing = stage.type("1+1")
        #expect(typing == PluginStage.Effect.none)
        #expect(stage.typed.isEmpty)
        let sending = stage.submit()
        #expect(sending == PluginStage.Effect.none)
        #expect(stage.result == nil)
        #expect(!stage.running)
    }

    @Test("an installed script or prompt plugin is tried, a link plugin only previewed")
    func modes() throws {
        #expect(try offlineStage().mode == .trial)
        #expect(try onlineStage().mode == .trial)
        #expect(PluginStage(try LibPage.installedItem(type: "prompt")).mode == .trial)
        #expect(PluginStage(try LibPage.installedItem(local: true)).mode == .trial)
        #expect(PluginStage(try LibPage.installedItem(type: "link")).mode == .linkPreview)
    }

    @Test("a new stage holds its item and nothing else")
    func initial() throws {
        let item = try LibPage.installedItem()
        let stage = PluginStage(item)
        #expect(stage.item == item)
        #expect(stage.typed.isEmpty)
        #expect(stage.result == nil)
        #expect(stage.error == nil)
        #expect(!stage.running)
    }

    @Test("an offline plugin runs 200 ms after typing stops")
    func debounce() throws {
        var stage = try offlineStage()
        let effect = stage.type("23*17")
        let number = try #require(ticket(of: effect))
        #expect(effect == .runAfter(0.2, "23*17", ticket: number))
        #expect(stage.typed == "23*17")
        stage.finished(ticket: number, .success("391"))
        #expect(stage.result == "391")
        #expect(stage.error == nil)
        #expect(!stage.running)
    }

    @Test("each keystroke has a new ticket and only the last answer is shown")
    func staleOffline() throws {
        var stage = try offlineStage()
        let first = try #require(ticket(of: stage.type("2")))
        let second = try #require(ticket(of: stage.type("2+2")))
        #expect(first != second)
        stage.finished(ticket: first, .success("old"))
        #expect(stage.result != "old")
        stage.finished(ticket: second, .success("4"))
        stage.finished(ticket: first, .success("old"))
        #expect(stage.result == "4")
        stage.finished(ticket: first, .failure(PluginStage.Failure(message: "late")))
        #expect(stage.result == "4")
        #expect(stage.error == nil)
    }

    @Test("clearing the field runs nothing and drops a late answer")
    func cleared() throws {
        var stage = try offlineStage()
        let number = try #require(ticket(of: stage.type("2+2")))
        let typedEffect = stage.type("")
        #expect(!runs(typedEffect))
        stage.finished(ticket: number, .success("4"))
        #expect(stage.typed.isEmpty)
        #expect(stage.result == nil)
    }

    @Test("a plugin with a host runs only on Return")
    func returnForHosts() throws {
        var stage = try onlineStage()
        for text in ["A", "AA", "AAPL"] {
            let typedEffect = stage.type(text)
            #expect(!runs(typedEffect))
        }
        #expect(stage.typed == "AAPL")
        #expect(!stage.running)
        let effect = stage.submit()
        let number = try #require(ticket(of: effect))
        #expect(effect == .run("AAPL", ticket: number))
        #expect(stage.running)
        stage.finished(ticket: number, .success("AAPL 336.64"))
        #expect(stage.result == "AAPL 336.64")
        #expect(!stage.running)
    }

    @Test("a prompt plugin runs only on Return, installed from the library or local", arguments: [false, true])
    func returnForPrompts(local: Bool) throws {
        var stage = PluginStage(try LibPage.installedItem("polish", type: "prompt", local: local))
        let typedEffect = stage.type("hello")
        #expect(!runs(typedEffect))
        let effect = stage.submit()
        let number = try #require(ticket(of: effect))
        #expect(effect == .run("hello", ticket: number))
    }

    @Test("Return on an empty field sends nothing")
    func emptyReturn() throws {
        var stage = try onlineStage()
        let sent = stage.submit()
        #expect(!runs(sent))
        _ = stage.type("A")
        _ = stage.type("")
        let sent2 = stage.submit()
        #expect(!runs(sent2))
        #expect(!stage.running)
    }

    @Test("a link plugin never runs", arguments: [false, true])
    func link(local: Bool) throws {
        var stage = PluginStage(try LibPage.installedItem("x", type: "link", local: local))
        let typedEffect = stage.type("hello")
        #expect(!runs(typedEffect))
        #expect(stage.typed == "hello")
        let sent = stage.submit()
        #expect(!runs(sent))
        #expect(!stage.running)
    }

    @Test("a failure shows its message, and the next good answer clears it")
    func failure() throws {
        var stage = try onlineStage()
        _ = stage.type("ZZZZ")
        let first = try #require(ticket(of: stage.submit()))
        stage.finished(ticket: first, .failure(PluginStage.Failure(message: "no such symbol")))
        #expect(stage.error == "no such symbol")
        #expect(stage.result == nil)
        #expect(!stage.running)
        _ = stage.type("AAPL")
        let second = try #require(ticket(of: stage.submit()))
        stage.finished(ticket: second, .success("ok"))
        #expect(stage.result == "ok")
        #expect(stage.error == nil)
    }

    @Test("typing while a request is out sends nothing, and only the next Return's answer counts")
    func typingWhileRunning() throws {
        var stage = try onlineStage()
        _ = stage.type("A")
        let first = try #require(ticket(of: stage.submit()))
        let typedEffect = stage.type("AB")
        #expect(!runs(typedEffect))
        let second = try #require(ticket(of: stage.submit()))
        #expect(first != second)
        stage.finished(ticket: first, .success("old"))
        #expect(stage.result != "old")
        stage.finished(ticket: second, .success("new"))
        #expect(stage.result == "new")
    }

    @Test("choosing another plugin cancels the run and a late answer is never shown")
    func chooseAnother() throws {
        var stage = try onlineStage()
        _ = stage.type("AAPL")
        let old = try #require(ticket(of: stage.submit()))
        let other = try LibPage.installedItem("calc")
        let chosen = stage.choose(other)
        #expect(chosen == .cancel)
        #expect(stage.item == other)
        #expect(stage.typed.isEmpty)
        #expect(stage.result == nil)
        #expect(!stage.running)
        stage.finished(ticket: old, .success("late"))
        #expect(stage.result == nil)
        let new = try #require(ticket(of: stage.type("1+1")))
        #expect(new != old)
        stage.finished(ticket: old, .failure(PluginStage.Failure(message: "late")))
        #expect(stage.error == nil)
        stage.finished(ticket: new, .success("2"))
        #expect(stage.result == "2")
    }

    @Test("choosing another plugin cancels a run still waiting for its debounce")
    func chooseWhileWaiting() throws {
        var stage = try offlineStage()
        let old = try #require(ticket(of: stage.type("1+1")))
        let chosen = stage.choose(try LibPage.availableItem("xe"))
        #expect(chosen == .cancel)
        stage.finished(ticket: old, .success("2"))
        #expect(stage.result == nil)
        #expect(stage.mode == .demo)
    }

    @Test("a shown answer does not follow to another plugin")
    func resultCleared() throws {
        var stage = try offlineStage()
        let number = try #require(ticket(of: stage.type("1+1")))
        stage.finished(ticket: number, .success("2"))
        _ = stage.choose(try LibPage.installedItem("other"))
        #expect(stage.result == nil)
        #expect(stage.typed.isEmpty)
    }

    @Test("installing turns the demo into a trial and removal turns it back")
    func installAndRemove() throws {
        var stage = PluginStage(try LibPage.availableItem("calc"))
        _ = stage.choose(try LibPage.installedItem("calc"))
        #expect(stage.mode == .trial)
        let number = try #require(ticket(of: stage.type("1+1")))
        let chosen = stage.choose(try LibPage.availableItem("calc"))
        #expect(chosen == .cancel)
        #expect(stage.mode == .demo)
        #expect(stage.typed.isEmpty)
        stage.finished(ticket: number, .success("2"))
        #expect(stage.result == nil)
        #expect(!stage.running)
    }

    @Test("an update while running cancels, and the old version's answer is dropped")
    func updateWhileRunning() throws {
        var stage = try onlineStage()
        _ = stage.type("AAPL")
        let number = try #require(ticket(of: stage.submit()))
        let updated = try LibPage.installedItem("stock", version: "1.1.0", hosts: ["query1.finance.yahoo.com"])
        let chosen = stage.choose(updated)
        #expect(chosen == .cancel)
        #expect(stage.item.version == "1.1.0")
        #expect(!stage.running)
        stage.finished(ticket: number, .success("old"))
        #expect(stage.result == nil)
    }
}
