import Foundation

extension Config {
    static func decodeUpdates(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) throws -> (Bool, Bool, Bool) {
        (
            try c.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? d.checkForUpdates,
            try c.decodeIfPresent(Bool.self, forKey: .notifiesUpdates) ?? d.notifiesUpdates,
            try c.decodeIfPresent(Bool.self, forKey: .installsUpdates) ?? d.installsUpdates
        )
    }

    static func decodeUpdateRequests(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) throws -> (Bool, Bool) {
        (
            try c.decodeIfPresent(Bool.self, forKey: .betaUpdates) ?? d.betaUpdates,
            try c.decodeIfPresent(Bool.self, forKey: .sendsInstallID) ?? d.sendsInstallID
        )
    }

    func encodeUpdates(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(checkForUpdates, forKey: .checkForUpdates)
        if !notifiesUpdates { try c.encode(notifiesUpdates, forKey: .notifiesUpdates) }
        if !installsUpdates { try c.encode(installsUpdates, forKey: .installsUpdates) }
        if betaUpdates { try c.encode(betaUpdates, forKey: .betaUpdates) }
        if !sendsInstallID { try c.encode(sendsInstallID, forKey: .sendsInstallID) }
    }
}
