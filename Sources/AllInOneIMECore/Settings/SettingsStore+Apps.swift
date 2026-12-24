import Foundation

extension SettingsStore {
    public func changeProfile(_ app: String, _ change: (inout AppProfile) -> Void) {
        config.changeProfile(for: app, change)
        save()
    }

    public func removeProfile(_ app: String) {
        config.removeProfile(for: app)
        save(wholly: [["appProfiles", app]])
    }
}
