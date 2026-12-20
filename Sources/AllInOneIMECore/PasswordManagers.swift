import Foundation

public enum PasswordManagers {
    static let bundleIDs = [
        "com.1password.", "com.agilebits.", "com.apple.passwords", "com.apple.keychainaccess", "com.bitwarden.",
        "org.keepassxc.", "com.markmcguill.strongbox", "in.sinew.enpass", "com.outercorner.secrets", "com.nordsec.nordpass",
        "com.keepersecurity.", "me.proton.pass", "com.siber.roboform", "com.dashlane.", "com.lastpass.", "com.hicknhacksoftware.macpass",
    ]
    static let programs: Set<String> = [
        "1password.exe", "bitwarden.exe", "keepassxc.exe", "keepass.exe", "enpass.exe", "nordpass.exe",
        "keeperpasswordmanager.exe", "proton pass.exe", "roboform.exe", "dashlane.exe",
    ]

    public static func contains(_ app: String?) -> Bool {
        guard let app = app?.lowercased() else { return false }
        if app.hasPrefix("win:") { return programs.contains(String(app.dropFirst(4))) }
        return bundleIDs.contains { app.hasPrefix($0) }
    }
}
