import Foundation

extension InputSession {
    var shiftHoldTranslates: Bool {
        services.loadSettings().translateAsYouType || services.suggestions.translateAsYouType()
    }
}
