import Foundation

extension Config {
    static func decodeUpdates(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) throws -> (Bool, Bool, Bool) {
        (
            try c.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? d.checkForUpdates,
            try c.decodeIfPresent(Bool.self, forKey: .notifiesUpdates) ?? d.notifiesUpdates,
            try c.decodeIfPresent(Bool.self, forKey: .installsUpdates) ?? d.installsUpdates
        )
    }

    func encodeUpdates(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(checkForUpdates, forKey: .checkForUpdates)
        if !notifiesUpdates { try c.encode(notifiesUpdates, forKey: .notifiesUpdates) }
        if !installsUpdates { try c.encode(installsUpdates, forKey: .installsUpdates) }
        if !sendsInstallID { try c.encode(sendsInstallID, forKey: .sendsInstallID) }
    }
}
