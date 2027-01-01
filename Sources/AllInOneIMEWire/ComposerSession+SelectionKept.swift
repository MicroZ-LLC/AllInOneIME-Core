import AllInOneIMECore
import Foundation

extension ComposerSession {
    private static let replacementChecks: [TimeInterval] = [0.3, 0.7]

    func learnsIfNotReplaced(_ selection: Composer.Selection, by text: String) {
        guard host.learnedHabits != nil, !field.app.isEmpty, !host.runsWhatIsTyped(self), !selection.text.isEmpty,
            selection.text != text
        else { return }
        looksAtSelection(selection, Self.replacementChecks[...], focus: focusSerial)
    }

    private func looksAtSelection(_ selection: Composer.Selection, _ checks: ArraySlice<TimeInterval>, focus: UInt32) {
        guard let wait = checks.first else {
            if host.learnedHabits?.turnSelectionOff(in: field.app) == true {
                log("session \(sid): the field didn't take a result in place of the selection; its selection isn't used there again")
            }
            return
        }
        host.later(wait) { [weak self] in
            self?.whenAlive { [weak self] in
                guard let self, isFocused, focusSerial == focus else { return }
                askField { [weak self] context in
                    guard let self, let context, context.selText == selection.text,
                        selection.range == nil || context.selection == selection.range
                    else { return }
                    looksAtSelection(selection, checks.dropFirst(), focus: focus)
                }
            }
        }
    }
}
