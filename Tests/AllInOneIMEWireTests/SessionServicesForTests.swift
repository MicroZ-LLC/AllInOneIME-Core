@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation

extension SessionServices {
    static func forTests(
        _ converter: Converter, _ config: @escaping () -> Config, store: AutocompleteStore, clock: AllInOneIMEWire.ManualClock
    ) -> SessionServices {
        var services = SessionServices(converter: converter, loadSettings: config)
        services.autocomplete = store
        services.uptime = { clock.now }
        services.parseReminder = { ReminderDraft(title: $0) }
        return services
    }
}

extension ComposerSession {
    func uses(_ services: SessionServices) {
        input.services = services
        watchField()
        watchHeldKeys()
        watchClipboard()
    }

    func choose(row: Int) { told(.pick(row), from: .click) }
}
