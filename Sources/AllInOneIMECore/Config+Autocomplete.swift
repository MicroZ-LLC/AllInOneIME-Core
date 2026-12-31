import Foundation

extension Config {
    public var cloudAutocompleteAllowed: Bool {
        cloudAutocompleteMac != nil && cloudAutocompleteMac == Platform.current.machineID
    }

    var autocompleteAgreed: Bool { autocomplete && cloudAutocompleteAllowed }

    public mutating func turnAutocomplete(_ on: Bool) {
        autocomplete = on
        cloudAutocompleteMac = on ? Platform.current.machineID : nil
    }

    public var autocompleteConfig: Config {
        var config = self
        config.provider = .hosted
        return config
    }

    static func decodeAutocomplete(
        _ c: KeyedDecodingContainer<CodingKeys>, default d: Config
    ) -> ((Bool, String?), (Bool, [String: Bool])) {
        let on = (try? c.decodeIfPresent(Bool.self, forKey: .autocomplete)).flatMap { $0 } ?? d.autocomplete
        let mac = (try? c.decodeIfPresent(String.self, forKey: .cloudAutocompleteMac)).flatMap { $0 }
        return ((on, mac), decodeHolidays(c))
    }

    private static func decodeHolidays(_ c: KeyedDecodingContainer<CodingKeys>) -> (Bool, [String: Bool]) {
        (
            (try? c.decodeIfPresent(Bool.self, forKey: .calendarHolidays)).flatMap { $0 } ?? false,
            (try? c.decodeIfPresent([String: Bool].self, forKey: .holidayCalendars)).flatMap { $0 } ?? [:]
        )
    }

    func encodeAutocomplete(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        if autocomplete { try c.encode(autocomplete, forKey: .autocomplete) }
        try c.encodeIfPresent(cloudAutocompleteMac, forKey: .cloudAutocompleteMac)
        if calendarHolidays { try c.encode(calendarHolidays, forKey: .calendarHolidays) }
        if !holidayCalendars.isEmpty { try c.encode(holidayCalendars, forKey: .holidayCalendars) }
    }
}
