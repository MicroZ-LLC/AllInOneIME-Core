import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class Addon079Host {
    let host: FakeHost
    let contactReads = Locked(initialState: 0)

    static let book = [Contact(name: "Ann Lee", handles: ["+1 555 0100"])]

    init(_ config: Config, plugins: [InstalledPlugin] = [], usage: CommandUsage = CommandUsage()) {
        var services = SessionServices(loadSettings: { config })
        services.levelOne = { .engine(FakeEngine()) }
        services.programInstalled = { _ in true }
        services.plugins = { _ in plugins }
        services.loadCommandUsage = { usage }
        let reads = contactReads
        services.loadContacts = {
            reads.withLock { $0 += 1 }
            return Self.book
        }
        services.cachedContacts = {
            reads.withLock { $0 += 1 }
            return Self.book
        }
        host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
    }

    var listed: [String] {
        let rows = host.composer.oneAtRows.compactMap(\.command?.name)
        return rows.isEmpty ? host.composer.paletteMatches.map(\.name) : rows
    }

    var panelText: String {
        (host.panel?.rows ?? []).map { $0.text + " " + $0.comment }.joined(separator: "\n")
    }

    var picksRecipients: Bool { host.composer.recipientQuery != nil }

    func list(_ query: String = "") -> [String] {
        host.press(FakeHost.at)
        host.type(query)
        return listed
    }
}
