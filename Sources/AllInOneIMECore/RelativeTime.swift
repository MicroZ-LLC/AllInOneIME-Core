import Foundation

public enum RelativeTime {
    public enum Style: Sendable {
        case short
        case shortThenDate
    }

    public static func ago(_ date: Date, now: Date, language: String, style: Style) -> String {
        let t = InterfaceWords(language: language)
        let seconds = now.timeIntervalSince(date)
        guard seconds >= 60 else { return t.tr("刚刚", "just now") }
        let (minutes, hours, days) = (
            Int(clamping: seconds / 60, rounding: .down), Int(clamping: seconds / 3600, rounding: .down),
            Int(clamping: seconds / 86400, rounding: .down)
        )
        if hours < 1 { return t.tr("\(minutes) 分钟前", "\(minutes) min ago") }
        if days < 1 { return t.tr("\(hours) 小时前", "\(hours) hr ago") }
        guard style == .short else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: language == "en" ? "en_US" : language)
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }
        return days == 1 ? t.tr("1 天前", "1 day ago") : t.tr("\(days) 天前", "\(days) days ago")
    }
}
