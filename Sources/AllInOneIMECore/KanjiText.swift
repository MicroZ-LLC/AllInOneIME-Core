import Foundation

enum KanjiText {
    static func fitsJapanese(_ text: String) -> Bool {
        let han = String(String.UnicodeScalarView(text.unicodeScalars.filter(\.properties.isIdeographic)))
        guard !han.isEmpty, !han.contains(where: chineseOnly.contains) else { return false }
        return han.allSatisfy { $0 == "〇" || String($0).data(using: .shiftJIS) != nil }
    }

    private static let chineseOnly = Set("們你您她嗎呢吧啊沒這哪說很給還讓跟麼啦哦會學發對來經關實點樣當氣變體圖鐵區單數價轉處檔總續帶舊曉讀寫賣號")
}
