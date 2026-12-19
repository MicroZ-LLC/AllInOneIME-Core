import Foundation

extension ICloudSync {
    /// The config file a sync run read (`ICloudSyncEngine.run`: `Config.loadFollowingLinks`), by the path it read it by,
    /// while the run writes the config (`whileWriting`): `writeConfig` binds its write to it (`AIConfig.writing`'s
    /// `readFrom`), so a profile switched during the run (config.json, or a folder link on its path, re-pointed to another
    /// profile's file) refuses the write, and never gets a value worked out against the profile read. Held here rather
    /// than passed: the run writes through its `writeConfig` closure (`ICloudSyncEngine.writeConfig`, public, which the
    /// app sets with the four values it has always had), and that closure calls `writeConfig` on the app's main thread
    /// while the run's thread waits for it.
    private static let runReads = RunReads()

    private final class RunReads: @unchecked Sendable {  // under `lock`
        let lock = NSLock()
        var files: [String: SystemFileOps.LinkTarget] = [:]
    }

    /// `write` (a run's call of its `writeConfig`), with `file` the config file the run read from `url` (none there, a new
    /// user's settings: where none was, which a run with sync off never writes) for `writeConfig` to bind its write to
    /// (`runRead`) until it returns.
    static func whileWriting<T>(_ url: URL, readFrom file: SystemFileOps.LinkTarget?, _ write: () throws -> T) rethrows -> T {
        guard let file else { return try write() }
        runReads.lock.withLock { runReads.files[url.path] = file }
        defer { runReads.lock.withLock { runReads.files[url.path] = nil } }
        return try write()
    }

    /// The config file a sync run writing `url` now read it from (`whileWriting`); nil when no run is writing it.
    static func runRead(of url: URL) -> SystemFileOps.LinkTarget? {
        runReads.lock.withLock { runReads.files[url.path] }
    }
}
