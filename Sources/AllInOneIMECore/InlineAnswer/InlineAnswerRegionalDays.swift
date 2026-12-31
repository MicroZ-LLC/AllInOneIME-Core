import Foundation

extension InlineAnswer {
    static let mothersDays = regional([
        (
            .weekday(.sunday, ofTheMonth: 2, month: 5),
            "US CN TW HK MO JP SG MY CA AU NZ DE AT CH IT NL DK FI EE LV IS GR CY MT HR CZ SK UA TR IN PK BD LK PH ZA BR CL CO PE UY VE PR"
        ),
        (.weekday(.sunday, ofTheMonth: 1, month: 5), "ES PT HU LT RO"),
        (.weekday(.sunday, ofTheMonth: 5, month: 5), "SE"),
        (.weekday(.sunday, ofTheMonth: 2, month: 2), "NO"),
        (.on(month: 5, day: 10), "MX SV"), (.on(month: 5, day: 26), "PL"), (.on(month: 8, day: 12), "TH"),
    ])

    static let fathersDays = regional([
        (
            .weekday(.sunday, ofTheMonth: 3, month: 6),
            "US CN HK MO JP SG MY CA GB IE FR NL HU GR CY MT CZ SK UA TR IN PK BD LK PH ZA MX AR CL CO PE VE PR"
        ),
        (.on(month: 8, day: 8), "TW"), (.weekday(.sunday, ofTheMonth: 1, month: 9), "AU NZ"),
        (.weekday(.sunday, ofTheMonth: 2, month: 8), "BR"), (.on(month: 3, day: 19), "ES IT PT"),
        (.weekday(.sunday, ofTheMonth: 2, month: 11), "EE FI IS NO SE"), (.weekday(.sunday, ofTheMonth: 2, month: 9), "LV"),
        (.weekday(.sunday, ofTheMonth: 2, month: 6), "AT"), (.weekday(.sunday, ofTheMonth: 1, month: 6), "LT"),
        (.weekday(.sunday, ofTheMonth: 2, month: 5), "RO"), (.on(month: 6, day: 5), "DK"), (.on(month: 6, day: 23), "PL"),
        (.on(month: 12, day: 5), "TH"),
    ])

    static func thanksgiving(in region: String) -> NamedDay? {
        switch region {
        case "CA": .weekday(.monday, ofTheMonth: 2, month: 10)
        case "GD", "LC", "LR", "NF", "NL": nil
        default: .weekday(.thursday, ofTheMonth: 4, month: 11)
        }
    }

    static let yearsWithQingmingOnThe5th: Set = [2026, 2027, 2030, 2031, 2034, 2035, 2038, 2039, 2043, 2047]

    private static func regional(_ days: [(day: NamedDay, regions: String)]) -> [String: NamedDay] {
        let each = days.flatMap { day, regions in regions.split(separator: " ").map { (String($0), day) } }
        return Dictionary(each, uniquingKeysWith: { first, _ in first })
    }
}
