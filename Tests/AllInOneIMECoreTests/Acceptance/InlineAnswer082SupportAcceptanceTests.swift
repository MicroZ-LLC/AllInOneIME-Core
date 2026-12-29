import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum InlineAnswer082 {
    static let mail = "chen@example.com"
    static let link = "https://example.com/a/plan?id=7#top"
    static let tuesday = InlineAnswer079.date(2026, 12, 29, 17)
    static let perDollar: [String: Double] = [
        "USD": 1, "CNY": 6.706851, "TWD": 31.959582, "JPY": 158.287265, "EUR": 0.9, "GBP": 0.75, "HKD": 7.8, "KRW": 1400,
        "CAD": 1.4, "AUD": 1.5, "SGD": 1.3, "CHF": 0.8, "THB": 33, "INR": 88, "RUB": 80, "TRY": 40, "ALL": 90,
    ]

    static func rates(fetchedAt: Date = tuesday) -> CurrencyRates { CurrencyRates(perDollar: perDollar, fetchedAt: fetchedAt) }

    static func setting(now: Date = tuesday, zone: String = InlineAnswer079.shanghai, region: String = "CN", ui: String = "en",
                        rates: CurrencyRates? = nil, mail: String? = nil, link: String? = nil) -> InlineAnswer.Setting {
        var setting = InlineAnswer079.setting(now: now, zone: zone, region: region, ui: ui)
        (setting.rates, setting.mail, setting.link) = (rates, mail, link)
        return setting
    }

    static func knowingAll(region: String = "CN", ui: String = "en") -> InlineAnswer.Setting {
        setting(region: region, ui: ui, rates: rates(), mail: mail, link: link)
    }

    static func answer(_ before: String, after: String = "", _ setting: InlineAnswer.Setting = knowingAll()) -> InlineAnswer.Answer? {
        InlineAnswer.answer(before: before, after: after, in: setting)
    }

    static func expect(_ before: String, _ kind: InlineAnswer.Kind, _ text: String, alone: String?, replaces: Bool = false,
                       _ setting: InlineAnswer.Setting = knowingAll(), sourceLocation: SourceLocation = #_sourceLocation) {
        let answer = answer(before, setting), told: Comment = "\(before.debugDescription)"
        #expect(answer?.kind == kind, told, sourceLocation: sourceLocation)
        #expect(answer?.text == text, told, sourceLocation: sourceLocation)
        #expect(answer?.alone == alone, told, sourceLocation: sourceLocation)
        #expect(answer?.replaces == replaces, told, sourceLocation: sourceLocation)
    }

    static func nothingInAnySetting(_ before: String, after: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        for (region, ui) in [("CN", "zh-Hans"), ("US", "en"), ("TW", "zh-Hant"), ("CN", "en")] {
            let answer = answer(before, after: after, knowingAll(region: region, ui: ui))
            #expect(answer == nil, "\(before.debugDescription) gave \(answer?.text.debugDescription ?? "")", sourceLocation: sourceLocation)
        }
    }
}

enum InlineAnswer082Session {
    typealias Rig = InlineAnswer079Session.Rig
    typealias Settings = InlineAnswer079Session.Settings

    static let shiftTab = KeyEvent(keyCode: VirtualKey.tab, characters: "\u{19}", modifiers: .shift)

    static func rig(_ settings: Settings = Settings(), region: String = "CN", store: AutocompleteStore = AutocompleteStore(),
                    _ adjust: (inout SessionServices) -> Void = { _ in }) -> Rig {
        InlineAnswer079Session.rig(settings, store: store) { services in
            services.inlineAnswerPlace = {
                InlineAnswer.Place(timeZone: TimeZone(identifier: InlineAnswer079.shanghai)!, region: region)
            }
            adjust(&services)
        }
    }

    static func shows(_ r: Rig, _ typed: String, _ ghost: String?, sourceLocation: SourceLocation = #_sourceLocation) {
        r.host.document = String(typed.dropLast())
        r.host.focus()
        r.host.type(String(typed.suffix(1)))
        #expect(r.host.ghost == ghost, "\(typed)", sourceLocation: sourceLocation)
        r.clock.advance(0.5)
    }

    static func takes(_ r: Rig, _ key: KeyEvent, leaving document: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(r.host.press(key), "the key is the answer's", sourceLocation: sourceLocation)
        #expect(r.host.document == document, sourceLocation: sourceLocation)
        #expect(r.host.ghost == nil, sourceLocation: sourceLocation)
    }

    static func leavesToTheApp(_ r: Rig, _ key: KeyEvent, sourceLocation: SourceLocation = #_sourceLocation) {
        let document = r.host.document
        #expect(!r.host.press(key), "the key is the app's", sourceLocation: sourceLocation)
        #expect(r.host.document == document, sourceLocation: sourceLocation)
        #expect(r.host.ghost == nil, sourceLocation: sourceLocation)
    }
}
