import Foundation

struct ToldMeasure {
    var line: String

    func holds(_ answer: String) -> Bool {
        let numbers = ToldNumbers(line)
        guard let number = numbers.only else { return false }
        let units = Self.names.found(in: numbers.characters)
        guard let told = units.first(where: { saysIt(answer, numbers.characters, number, $0) }) else { return false }
        let measure = number.range.lowerBound..<max(number.range.upperBound, told.range.upperBound)
        let ask = PlainAsk(characters: numbers.characters, amount: measure, names: units)
        let text = line.lowercased()
        let isADifference = Self.temperatures.contains(told.tag) && Self.differs(text)
        return told.tag != "oz" && !isADifference && ask.isAllThatFollows && ask.isForOne
            && !Self.notTheMeasure.contains(where: text.contains)
            && units.allSatisfy { $0.tag == told.tag || $0.tag == Self.unit(of: answer) }
    }

    private static let temperatures: Set = ["°c", "°f", "kelvin"]

    private static func differs(_ line: String) -> Bool {
        let bare = ["预热", "預熱", "加热", "加熱", "最高", "最低", "高温", "高溫", "低温", "低溫"].reduce(line) { $0.replacingOccurrences(of: $1, with: "") }
        return bare.contains(where: "比高低冷热熱差±".contains) || bare.contains("+/-")
            || bare.split { !$0.isLetter }.contains { ["than", "by", "up", "down", "within", "off", "plus", "minus"].contains($0) }
    }

    private static let notTheMeasure = [
        "高了", "低了", "升", "降", "涨", "漲", "差了", "相差", "温差", "溫差", "压", "壓", "drop", "rose", "fell", "pressure", "tire", "warmer", "colder",
        "cooler",
        "hotter", "difference",
    ]

    private func saysIt(_ answer: String, _ characters: [Character], _ number: ToldNumbers.Number, _ unit: ToldNames.Named) -> Bool {
        let last = max(unit.range.upperBound, number.range.upperBound)
        return (last...last + 2).contains { end in
            guard end <= characters.count else { return false }
            let written = String(characters[..<end].suffix(InlineAnswer.scanned)).replacingOccurrences(of: "-mile", with: " mile")
            return InlineAnswer.unit.matches(InlineAnswerLine(written), Self.anywhere).contains { match in
                [InlineAnswer.Wording.english, .simplified, .traditional].contains { wording in
                    match.text(wording).map { ToldValue.bare(.init(kind: .unit, text: $0)) } == answer
                }
            }
        }
    }

    private static let anywhere = InlineAnswer.Setting(
        now: .distantPast, timeZone: .gmt, region: "US", interfaceLanguage: "en", writesChinese: false)

    private static func unit(of answer: String) -> String? {
        let all = answer.split(separator: " ").last.map(String.init) ?? answer
        return names.found(in: Array(answer)).last?.tag ?? sameUnits.first { $0.contains(all.lowercased()) }?.first
    }

    private static let names = ToldNames(
        sameUnits.reduce(into: [:]) { tags, unit in for name in unit { tags[name] = unit.first } },
        onlyBehindANumber: ["m", "g", "l", "in", "码", "碼", "尺", "寸", "升", "克", "米"])

    private static let sameUnits = [
        ["km", "kilometer", "kilometers", "kilometre", "kilometres", "公里", "千米"], ["mile", "miles", "英里"],
        ["m", "meter", "meters", "metre", "metres", "米", "公尺"], ["ft", "foot", "feet", "英尺", "英呎"], ["yd", "yard", "yards", "码", "碼"],
        ["cm", "centimeter", "centimeters", "centimetre", "centimetres", "厘米", "公分"], ["mm", "millimeters", "millimetres", "毫米"],
        ["inch", "inches", "in", "英寸", "英吋"], ["尺"], ["寸"], ["kg", "kilo", "kilos", "kilogram", "kilograms", "公斤", "千克"],
        ["lb", "lbs", "pound", "pounds", "磅"], ["斤", "市斤"], ["stone"], ["g", "gram", "grams", "克", "公克"], ["oz", "ounce", "ounces", "盎司"],
        ["l", "liter", "liters", "litre", "litres", "升", "公升"], ["ml", "毫升"], ["gal", "gallon", "gallons", "加仑", "加侖"],
        ["m²", "square meters", "square metres", "square meter", "square metre", "sq m", "sqm", "平方米", "平米", "平方公尺", "平方"],
        ["ft²", "square feet", "square foot", "sq ft", "sqft", "平方英尺", "平方英呎"], ["亩", "畝", "acre", "acres"], ["坪"],
        ["km/h", "kph", "kmh", "公里/小时", "公里/小時", "公里每小时", "公里每小時"], ["mph", "miles per hour", "miles an hour"],
        ["°c", "℃", "celsius", "degrees celsius", "摄氏", "攝氏", "摄氏度", "攝氏度"],
        ["°f", "℉", "fahrenheit", "degrees fahrenheit", "华氏", "華氏", "华氏度", "華氏度"], ["kelvin", "开尔文"],
    ]
}
