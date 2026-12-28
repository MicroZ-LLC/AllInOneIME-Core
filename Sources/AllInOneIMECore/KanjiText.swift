import Foundation

enum KanjiText {
    static func fitsJapanese(_ text: String) -> Bool {
        let han = String(String.UnicodeScalarView(text.unicodeScalars.filter(\.properties.isIdeographic)))
        guard !han.isEmpty, !han.contains(where: chineseOnly.contains) else { return false }
        return han.allSatisfy { $0 == "〇" || String($0).data(using: .shiftJIS) != nil }
    }

    static func saysJapanese(_ text: String) -> Bool {
        if Language.isJapanese(text) { return true }
        let words =
            "曜|午前|午後|明後日|再来週|来週|時間後|週間後|令和|今晩|明晩|明朝|夕方|深夜|夜中|本日|毎[月週日年朝晩]|(?:朝|昼|(?<!平安)夜|晩|未明|夕)[0-9]{1,2}時|[(（][月火水木金土][)）]"
        return text.range(of: words, options: .regularExpression) != nil && fitsJapanese(text)
    }

    static func mixesJapaneseForms(_ text: String) -> Bool {
        text.contains("時") && text.contains(where: "会来学国医区点号体当図駅検発売読帰気楽対応実験戦転広円総経続関団写予".contains) && fitsJapanese(text)
    }

    private static let chineseOnly = Set(
        "們你您她嗎呢吧啊沒這哪說很給還讓跟麼啦哦啲嘅咗喺睇佢冇俾會學發對來經關實點樣當氣變體圖鐵區單數價轉處檔總續帶舊曉讀寫賣號"
            + "亞惡壓圍醫壹隱榮營衞驛圓鹽緣歐毆溫穩畫壞懷擴殼覺樂勸歡觀顏歸戲犧據擧虛峽挾敎强驅勳徑繼莖螢輕儉劍檢權獻縣險顯驗嚴恆鑛濟"
            + "殘絲齒辭濕釋從獸縱肅緖敍將燒稱證狀疊囑觸寢愼盡隨樞聲靜攝竊專戰淺潛纖踐錢雙壯爭聰莊裝騷藏屬墮滯擇擔膽團彈斷癡遲晝蟲"
            + "廳聽遞傳黨燈鬭獨繩貳腦霸廢蠻竝瓣舖豐飜滿藥譯餘譽搖謠賴亂覽畧獵綠淚勵禮隸靈齡戀爐勞錄灣")
}
