import Foundation

extension UpdateManifest {
    private enum CodingKeys: String, CodingKey {
        case schema, generated, version, build, minimumSystemVersion, url, sha256, size, notesURL, summary, share
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let share: Int?
        do {
            share = c.contains(.share) ? try c.decode(Int.self, forKey: .share) : nil
        } catch {
            share = 0
        }
        self.init(schema: try c.decode(Int.self, forKey: .schema),
                  generated: try c.decodeIfPresent(String.self, forKey: .generated),
                  version: try c.decode(String.self, forKey: .version),
                  build: try c.decode(String.self, forKey: .build),
                  minimumSystemVersion: try c.decode(String.self, forKey: .minimumSystemVersion),
                  url: try c.decode(String.self, forKey: .url),
                  sha256: try c.decode(String.self, forKey: .sha256),
                  size: try c.decode(Int64.self, forKey: .size),
                  notesURL: try c.decodeIfPresent(String.self, forKey: .notesURL),
                  summary: try c.decodeIfPresent([String: String].self, forKey: .summary),
                  share: share)
    }
}
