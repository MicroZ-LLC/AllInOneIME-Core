import Foundation

public enum PinyinLine {
    public struct Syllable: Equatable, Sendable {
        public var text: String
        public var before: String

        public init(_ text: String, before: String = " ") {
            self.text = text
            self.before = before
        }
    }

    public struct Whole: Equatable, Sendable {
        public var picked: String
        public var syllables: [Syllable]
        public var end: String

        public var letters: Int { picked.count + syllables.reduce(0) { $0 + $1.text.count } }

        public init(_ preedit: String) {
            picked = String(preedit.prefix { $0.unicodeScalars.contains { $0.properties.isIdeographic } })
            syllables = []
            var separator = "", current = ""
            for character in preedit.dropFirst(picked.count) {
                guard PinyinCaret.delimiters.contains(character) else { current.append(character); continue }
                if !current.isEmpty { syllables.append(Syllable(current, before: separator)); (current, separator) = ("", "") }
                separator.append(character)
            }
            if !current.isEmpty { syllables.append(Syllable(current, before: separator)); separator = "" }
            end = separator
        }

        public init(picked: String = "", syllables: [Syllable], end: String = "") {
            (self.picked, self.syllables, self.end) = (picked, syllables, end)
        }

        public func line(caretAfter letters: Int, apart: Bool = true) -> (text: String, caret: Int) {
            var text = picked, caret = min(max(letters, 0), picked.count), seen = picked.count
            for syllable in syllables {
                text += syllable.before
                let count = syllable.text.count
                if letters > seen, letters < seen + count {
                    for (offset, letter) in syllable.text.enumerated() {
                        if seen + offset == letters { caret = text.count } else if offset > 0, apart { text += " " }
                        text.append(letter)
                    }
                } else {
                    text += syllable.text
                    if seen + count == letters { caret = text.count }
                }
                seen += count
            }
            text += end
            return (text, letters >= seen ? text.count : caret)
        }

        public func syllableStart(before letters: Int) -> Int? {
            var starts = [picked.count], seen = picked.count
            for syllable in syllables.dropLast() {
                seen += syllable.text.count
                starts.append(seen)
            }
            return starts.last { $0 < letters }
        }
    }

    public static func split(_ letters: String) -> [String]? {
        let typed = Array(letters)
        guard !typed.isEmpty, typed.allSatisfy({ $0.isASCII && $0.isLowercase }) else { return nil }
        var best = Array(repeating: (cost: Int.max, length: 1), count: typed.count + 1)
        best[typed.count] = (0, 0)
        for start in stride(from: typed.count - 1, through: 0, by: -1) {
            for length in stride(from: min(6, typed.count - start), through: 1, by: -1) {
                let piece = String(typed[start..<start + length])
                let cost = syllables.contains(piece) ? 1 : length == 1 || ["zh", "ch", "sh"].contains(piece) ? 2 : nil
                guard let cost, best[start + length].cost != .max, cost + best[start + length].cost < best[start].cost else { continue }
                best[start] = (cost + best[start + length].cost, length)
            }
        }
        var pieces: [String] = [], at = 0
        while at < typed.count {
            pieces.append(String(typed[at..<at + best[at].length]))
            at += best[at].length
        }
        return pieces
    }

    static let syllables: Set<String> = Set(
        """
        a ai an ang ao ba bai ban bang bao bei ben beng bi bian biang biao bie bin bing bo bu ca cai can cang cao ce cei cen \
        ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu \
        cuan cui cun cuo da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo e ei en \
        eng er fa fan fang fei fen feng fiao fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui \
        gun guo ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia jian jiang jiao jie jin \
        jing jiong jiu ju juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai kuan kuang kui kun kuo la lai \
        lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lue lun luo lv lve ma mai man mang \
        mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan nang nao ne nei nen neng ni nian niang niao nie \
        nin ning niu nong nou nu nuan nue nuo nv nve o ou pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu \
        qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run \
        ruo sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang \
        shui shun shuo si song sou su suan sui sun suo ta tai tan tang tao te tei teng ti tian tiao tie ting tong tou tu tuan \
        tui tun tuo wa wai wan wang wei wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan \
        yang yao ye yi yin ying yo yong you yu yuan yue yun za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe \
        zhei zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
        """.split(separator: " ").map(String.init))
}
