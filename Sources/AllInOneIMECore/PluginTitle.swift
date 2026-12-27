import Foundation

public enum PluginTitle {
    public static func of(name: String, summary: String?) -> String {
        guard let summary,
            let end = summary.firstIndex(where: { "：:".contains($0) })
                ?? summary.firstIndex(where: { "，(（".contains($0) })
        else { return name }
        let title = summary[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? name : title
    }
}
