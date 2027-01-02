import AllInOneIMECore
import Foundation

struct InputModeTelling {
    var wanted = false
    var told: Input?
}

extension ComposerSession {
    func tellingInputMode(_ outputs: [Output], to capabilities: Set<String>) -> [Output] {
        inputMode.wanted = capabilities.contains(Hello.inputMode)
        return tellingInputMode(outputs)
    }

    func tellingInputMode(_ outputs: [Output]) -> [Output] {
        guard inputMode.wanted, isFocused, !leaving, !field.secure, inputMode.told != composer.input else { return outputs }
        inputMode.told = composer.input
        return outputs + [.inputMode(composer.input.rawValue)]
    }
}
