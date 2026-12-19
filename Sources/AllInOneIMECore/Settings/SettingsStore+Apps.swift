import Foundation

extension SettingsStore {
    /// Changes the profile of `app` (added if it has none, under the key it has in another case if so) and saves. One
    /// that sets nothing stays in the list while it is shown, and isn't saved: in the file, it loses the fields this
    /// version knows, and what's left of it (fields a later version wrote) stays (`AIConfig.merged`).
    public func changeProfile(_ app: String, _ change: (inout AppProfile) -> Void) {
        config.changeProfile(for: app, change)
        save()
    }

    /// Remove: the profile of `app` gone, and in the file as a whole, with the fields this version doesn't know (unlike
    /// a profile left setting nothing), in every spelling of its id the file has when it is written (`AIConfig.merged`'s
    /// `wholly`, ignoring case): one this version didn't read (of two, it reads one), or one written since, too.
    public func removeProfile(_ app: String) {
        config.removeProfile(for: app)
        save(wholly: [["appProfiles", app]])
    }
}
