import Foundation

extension Updater {
    public struct Found: Equatable, Sendable {
        public var manifest: UpdateManifest
        public var availability: UpdateAvailability
        public var data: Data
        public var signature: Data
        public var isBeta: Bool

        func isPreferred(to stable: Found) -> Bool {
            availability != .needsNewerSystem && SemVer.compare(manifest.version, stable.manifest.version) > 0
        }
    }

    public func latest(beta betaManifestURL: URL?) async throws -> Found {
        let stable = try await found(isBeta: false)
        guard let betaManifestURL else { return stable }
        var updater = self
        updater.manifestURL = betaManifestURL
        updater.installID = nil
        do {
            let beta = try await updater.found(isBeta: true)
            guard beta.isPreferred(to: stable) else { return stable }
            if beta.availability == .available { _ = try updater.archiveURL(beta.manifest) }
            return beta
        } catch UpdateError.http(status: 404, _) {
            return stable
        } catch {
            guard stable.availability == .available else { throw error }
            return stable
        }
    }

    private func found(isBeta: Bool) async throws -> Found {
        let (manifest, availability, data, signature) = try await check()
        return Found(manifest: manifest, availability: availability, data: data, signature: signature, isBeta: isBeta)
    }
}
