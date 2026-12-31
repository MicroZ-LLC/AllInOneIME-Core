import Foundation

public enum HanReadings {
    public static let maxReadings = 4

    public static func spellings(of word: String) -> [[String]] {
        var found: [[String]] = [[]]
        for scalar in word.unicodeScalars {
            let each = syllables(of: scalar)
            guard !each.isEmpty else { return [] }
            found = Array(found.flatMap { before in each.map { before + [$0] } }.prefix(maxReadings * maxReadings))
        }
        return Array(found.filter { !$0.isEmpty }.prefix(maxReadings))
    }

    public static func near(_ spelling: [String]) -> [[String]] {
        spelling.indices.flatMap { index in
            neighbours(of: spelling[index]).map { other in
                var changed = spelling
                changed[index] = other
                return changed
            }
        }
    }

    static func fits(_ word: String, _ spelling: [String]) -> Bool {
        guard word.unicodeScalars.count == spelling.count else { return false }
        return zip(word.unicodeScalars, spelling).allSatisfy { !splits($1) || syllables(of: $0).contains($1) }
    }

    static func own(_ spelling: [String], of word: String) -> [String] {
        guard word.unicodeScalars.count == spelling.count else { return spelling }
        return zip(word.unicodeScalars, spelling).map { scalar, typed in
            let readings = syllables(of: scalar), near = neighbours(of: typed)
            return readings.contains(typed) ? typed : readings.first(where: near.contains) ?? typed
        }
    }

    private static func splits(_ syllable: String) -> Bool {
        syllable.indices.dropFirst().contains {
            Pinyin.syllables.contains(String(syllable[..<$0])) && Pinyin.syllables.contains(String(syllable[$0...]))
        }
    }

    static func syllables(of scalar: Unicode.Scalar) -> [String] {
        guard scalar.properties.isIdeographic else { return [] }
        if let several = heteronyms[scalar] { return several }
        return ClipboardFilter.syllable(scalar).map { [$0] } ?? []
    }

    static func neighbours(of syllable: String) -> [String] {
        var found: [String] = []
        for (short, long) in [("in", "ing"), ("en", "eng"), ("an", "ang")] {
            if syllable.hasSuffix(long) {
                found.append(String(syllable.dropLast()))
            } else if syllable.hasSuffix(short) {
                found.append(syllable + "g")
            }
        }
        for flat in ["z", "c", "s"] {
            if syllable.hasPrefix(flat + "h") {
                found.append(flat + syllable.dropFirst(2))
            } else if syllable.hasPrefix(flat) {
                found.append(flat + "h" + syllable.dropFirst())
            }
        }
        return found.filter(Pinyin.syllables.contains)
    }

    static let heteronyms: [Unicode.Scalar: [String]] = {
        let table =
            "的 de di;地 di de;得 de dei;了 le liao;着 zhe zhao zhuo;行 xing hang;长 chang zhang;重 zhong chong;还 hai huan;都 dou du;"
            + "会 hui kuai;乐 le yue;觉 jue jiao;校 xiao jiao;调 diao tiao;参 can shen cen;差 cha chai;弹 dan tan;传 chuan zhuan;"
            + "藏 cang zang;朝 chao zhao;盛 sheng cheng;石 shi dan;单 dan shan chan;大 da dai;说 shuo shui;色 se shai;什 shen shi;"
            + "没 mei mo;模 mo mu;率 lv shuai;系 xi ji;解 jie xie;降 jiang xiang;角 jiao jue;给 gei ji;血 xue xie;薄 bo bao;"
            + "剥 bo bao;便 bian pian;称 cheng chen;乘 cheng sheng;畜 chu xu;否 fou pi;红 hong gong;划 hua;壳 ke qiao;落 luo la lao;"
            + "绿 lv lu;宁 ning;区 qu ou;曲 qu;塞 sai se;沈 shen;提 ti di;吓 xia he;咽 yan ye;育 yu yo;粘 zhan nian;折 zhe she;"
            + "仔 zi zai;卡 ka qia;似 si shi;熟 shu shou;谁 shei shui;那 na nei;这 zhe zhei;露 lu lou;削 xiao xue;查 cha zha;"
            + "柜 gui ju;期 qi ji;奇 qi ji;强 qiang jiang;圈 quan juan;厦 sha xia;省 sheng xing;识 shi zhi;属 shu zhu;宿 su xiu;"
            + "拓 tuo ta;尾 wei yi;吁 xu yu;脏 zang;扎 zha za;占 zhan;只 zhi;中 zhong;种 zhong chong;車 che ju;车 che ju;長 chang zhang;"
            + "還 hai huan;會 hui kuai;樂 le yue;覺 jue jiao;調 diao tiao;參 can shen cen;彈 dan tan;傳 chuan zhuan;單 dan shan chan;"
            + "說 shuo shui;沒 mei mo;給 gei ji;稱 cheng chen;殼 ke qiao;綠 lv lu;區 qu ou;識 shi zhi;屬 shu zhu;種 zhong chong;"
            + "這 zhe zhei;誰 shei shui;強 qiang jiang;降 jiang xiang"
        let entries = table.split(separator: ";").map { $0.split(separator: " ").map { String($0) } }
        return Dictionary(entries.compactMap { entry in entry[0].unicodeScalars.first.map { ($0, Array(entry.dropFirst())) } }) { $1 }
    }()
}
