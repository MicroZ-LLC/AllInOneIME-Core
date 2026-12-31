import Foundation

public enum AmountText {
    private static let bareDigits = 3...7
    private static let longest = 12

    static func halfWidth(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar in
                    guard (0xFF01...0xFF5E).contains(scalar.value), let ascii = Unicode.Scalar(scalar.value - 0xFEE0) else { return scalar }
                    return ascii
                }))
    }

    static func centsAskedInCapitals(_ text: String) -> Int64? {
        for word in ["大写", "大寫"] {
            if text.hasPrefix(word) { return cents(String(text.dropFirst(word.count)), marked: true) }
            if text.hasSuffix(word) { return cents(String(text.dropLast(word.count)), marked: true) }
        }
        return nil
    }

    public static func cents(_ text: String) -> Int64? { cents(text, marked: false) }

    private static func cents(_ text: String, marked asked: Bool) -> Int64? {
        var number = Substring(halfWidth(text.trimmingCharacters(in: .whitespaces)))
        var marked = asked
        if number.first == "¥" || number.first == "￥" || number.first == "\u{FFE5}" {
            number = number.dropFirst()
            marked = true
        } else if number.last == "元" {
            number = number.dropLast()
            marked = true
        }
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let first = parts.first, let whole = digits(of: first) else { return nil }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard parts.count == 1 || (1...2).contains(fraction.count) && isDigits(fraction) else { return nil }
        guard whole.count <= longest, whole == "0" || !whole.hasPrefix("0") else { return nil }
        let bare = !marked && parts.count == 1 && !first.contains(",")
        guard !bare || bareDigits.contains(whole.count) && whole != "0" else { return nil }
        guard let yuan = Int64(whole), let small = Int64((fraction + "00").prefix(2)) else { return nil }
        let cents = yuan * 100 + small
        return cents > 0 ? cents : nil
    }

    private static func isDigits(_ part: Substring) -> Bool { !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber } }

    private static func digits(of part: Substring) -> String? {
        let groups = part.split(separator: ",", omittingEmptySubsequences: false)
        guard groups.allSatisfy(isDigits), let first = groups.first else { return nil }
        guard groups.count == 1 || first.count <= 3 && groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        return groups.joined()
    }

    public static func grouped(_ cents: Int64) -> String {
        let whole = String(cents / 100)
        var grouped = ""
        for (index, digit) in whole.enumerated() {
            if index > 0, (whole.count - index) % 3 == 0 { grouped += "," }
            grouped.append(digit)
        }
        let small = cents % 100
        return grouped + "." + (small < 10 ? "0" : "") + String(small)
    }

    public static func capitals(_ cents: Int64, traditional: Bool = false) -> String {
        let yuan = cents / 100, jiao = Int(cents / 10 % 10), fen = Int(cents % 10)
        var text = whole(yuan)
        if yuan > 0 { text += "元" }
        if jiao == 0, fen == 0 {
            text += "整"
        } else {
            if jiao > 0 { text += digit(jiao) + "角" } else if yuan > 0 { text += "零" }
            if fen > 0 { text += digit(fen) + "分" }
        }
        guard traditional else { return text }
        let forms: [Character: Character] = ["贰": "貳", "叁": "參", "陆": "陸", "万": "萬", "亿": "億"]
        return String(text.map { forms[$0] ?? $0 })
    }

    private static func digit(_ value: Int) -> String {
        ["零", "壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖"][value]
    }

    private static func whole(_ yuan: Int64) -> String {
        let hundredMillions = Int(yuan / 100_000_000), tenThousands = Int(yuan / 10_000 % 10_000), ones = Int(yuan % 10_000)
        var text = hundredMillions > 0 ? group(hundredMillions) + "亿" : ""
        if tenThousands > 0 {
            if !text.isEmpty, tenThousands < 1_000 { text += "零" }
            text += group(tenThousands) + "万"
        }
        if ones > 0 {
            if !text.isEmpty, ones < 1_000 || tenThousands == 0 { text += "零" }
            text += group(ones)
        }
        return text
    }

    private static func group(_ value: Int) -> String {
        var text = "", gap = false
        for (place, unit) in [(1_000, "仟"), (100, "佰"), (10, "拾"), (1, "")] {
            let one = value / place % 10
            if one == 0 {
                gap = !text.isEmpty
                continue
            }
            if gap { text += "零" }
            gap = false
            text += digit(one) + unit
        }
        return text
    }
}
