import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("PluginLibraryPage079: readable names")
struct PluginLibraryPage079TitleAcceptanceTests {
    @Test("the summary up to its first colon, else first Chinese comma or bracket", arguments: [
        ("发到 Bluesky：打开发帖框，文字已填好", "发到 Bluesky"),
        ("Post to Bluesky: opens the composer with your text", "Post to Bluesky"),
        ("计算器，本机离线", "计算器"),
        ("日期计算（日历）", "日期计算"),
        ("Days (calendar)", "Days"),
        ("计算器，本机离线：加减乘除", "计算器，本机离线"),
        ("Stocks (live): the price", "Stocks (live)"),
        ("股票（行情），现价", "股票"),
        ("股票，行情（现价）", "股票"),
    ])
    func fromSummary(summary: String, title: String) {
        #expect(PluginTitle.of(name: "plug", summary: summary) == title)
    }

    @Test("without a summary or a separator it is the name", arguments: [nil, "", "Calculator", "汇率换算"] as [String?])
    func name(summary: String?) {
        #expect(PluginTitle.of(name: "plug", summary: summary) == "plug")
    }

    @Test("a title is never empty", arguments: ["：只有说明", ": only text", "（括号）", "，逗号"])
    func neverEmpty(summary: String) {
        #expect(!PluginTitle.of(name: "plug", summary: summary).isEmpty)
    }
}

private struct ListedTone: Sendable {
    let color: IconToken.Color
    let ground, ink, darkInk: Int
}

private let listedTones = [
    ListedTone(color: .blue, ground: 0xE8F0FE, ink: 0x1A73E8, darkInk: 0x8AB4F8),
    ListedTone(color: .red, ground: 0xFCE8E6, ink: 0xD93025, darkInk: 0xF28B82),
    ListedTone(color: .yellow, ground: 0xFEF7E0, ink: 0xC26401, darkInk: 0xFDD663),
    ListedTone(color: .green, ground: 0xE6F4EA, ink: 0x1E8E3E, darkInk: 0x81C995),
    ListedTone(color: .purple, ground: 0xF3E8FD, ink: 0x9334E6, darkInk: 0xC58AF9),
    ListedTone(color: .cyan, ground: 0xE4F7FB, ink: 0x00838F, darkInk: 0x78D9EC),
    ListedTone(color: .orange, ground: 0xFEEFE3, ink: 0xD56E0C, darkInk: 0xFCAD70),
    ListedTone(color: .gray, ground: 0xF1F3F4, ink: 0x5F6368, darkInk: 0xBDC1C6),
    ListedTone(color: .indigo, ground: 0xE8EAF6, ink: 0x3F51B5, darkInk: 0x9FA8DA),
]

private let namedColors: [IconToken.Color] = [.red, .orange, .yellow, .green, .mint, .teal, .cyan, .blue, .indigo, .purple,
                                              .pink, .brown, .gray]

private func sampledHexes() -> [String] {
    var state: UInt64 = 0x2026_1222
    return (0..<200).map { _ in
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return String(format: "#%06X", Int(state >> 40))
    }
}

private let extremeHexes = ["#000000", "#FFFFFF", "#FF0000", "#00FF00", "#0000FF", "#FFFF00", "#00FFFF", "#FF00FF",
                            "#808080", "#010101", "#FEFEFE", "#1E1E1E", "#1185FE", "#E6162D"]

private func rgb(_ hex: Int) -> IconTone.RGB {
    IconTone.RGB(red: UInt8((hex >> 16) & 0xFF), green: UInt8((hex >> 8) & 0xFF), blue: UInt8(hex & 0xFF))
}

private func channels(_ color: IconTone.RGB) -> [Double] {
    [Double(color.red), Double(color.green), Double(color.blue)]
}

private func luminance(_ color: IconTone.RGB) -> Double {
    let linear = channels(color).map { value -> Double in
        let share = value / 255
        return share <= 0.04045 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
}

private func contrast(_ tone: IconTone) -> Double {
    let pair = [luminance(tone.ground), luminance(tone.ink)].sorted()
    return (pair[1] + 0.05) / (pair[0] + 0.05)
}

private func spread(_ color: IconTone.RGB) -> Double {
    let values = channels(color)
    return (values.max() ?? 0) - (values.min() ?? 0)
}

private func hue(_ color: IconTone.RGB) -> Double {
    let values = channels(color)
    let (red, green, blue) = (values[0], values[1], values[2])
    let top = max(red, green, blue), range = top - min(red, green, blue)
    guard range > 0 else { return 0 }
    let sector: Double
    if top == red {
        sector = (green - blue) / range
    } else if top == green {
        sector = (blue - red) / range + 2
    } else {
        sector = (red - green) / range + 4
    }
    return (sector * 60 + 360).truncatingRemainder(dividingBy: 360)
}

private func hueDistance(_ first: Double, _ second: Double) -> Double {
    let gap = abs(first - second)
    return min(gap, 360 - gap)
}

private func expectReadable(_ color: IconToken.Color, _ label: String) {
    let light = color.tone(dark: false), dark = color.tone(dark: true)
    #expect(contrast(light) >= 3, "\(label) light \(light)")
    #expect(contrast(dark) >= 3, "\(label) dark \(dark)")
    #expect(luminance(light.ground) > luminance(light.ink), "\(label): light mode is a light ground, darker glyph")
    #expect(luminance(dark.ink) > luminance(dark.ground), "\(label): dark mode is a dim ground, light glyph")
    #expect(luminance(light.ground) > 0.6, "\(label): light ground")
    #expect(luminance(dark.ground) < 0.2, "\(label): dim ground")
}

@Suite("PluginLibraryPage079: icon tones")
struct PluginLibraryPage079ToneAcceptanceTests {
    @Test("the listed tones, the dark ground being the dark ink at 16 % over #1E1E1E", arguments: 0..<9)
    func listed(row: Int) {
        let expected = listedTones[row]
        let light = expected.color.tone(dark: false), dark = expected.color.tone(dark: true)
        #expect(light.ground == rgb(expected.ground))
        #expect(light.ink == rgb(expected.ink))
        #expect(dark.ink == rgb(expected.darkInk))
        for (mixed, ink) in zip(channels(dark.ground), channels(rgb(expected.darkInk))) {
            #expect(abs(mixed - (0.16 * ink + 0.84 * 30)) <= 1)
        }
    }

    @Test("every named colour is at least 3:1 in both modes", arguments: 0..<13)
    func named(row: Int) {
        expectReadable(namedColors[row], "\(namedColors[row])")
    }

    @Test("mint, teal, pink and brown have tones of their own")
    func own() {
        let inks = namedColors.map { channels($0.tone(dark: false).ink) }
        #expect(Set(inks).count == namedColors.count)
    }

    @Test("200 sampled hex values and the extremes are at least 3:1 in both modes")
    func sampled() throws {
        let hexes = sampledHexes() + extremeHexes
        #expect(Set(sampledHexes()).count > 195)
        for hex in hexes {
            expectReadable(try #require(IconToken.Color.named(hex)), hex)
        }
    }

    @Test("black and every grayscale are readable and stay neutral", arguments: [0, 0.15, 0.25, 0.5, 0.75, 0.9, 1] as [Double])
    func grayscale(white: Double) {
        let color = IconToken.Color.grayscale(white)
        expectReadable(color, "grayscale \(white)")
        for dark in [false, true] {
            #expect(spread(color.tone(dark: dark).ink) <= 24)
            #expect(spread(color.tone(dark: dark).ground) <= 24)
        }
    }

    @Test("an author's colour keeps its hue", arguments: ["#FF0000", "#00FF00", "#0000FF", "#1185FE", "#E6162D", "#FF8800", "#8800FF"])
    func keepsHue(hex: String) throws {
        let color = try #require(IconToken.Color.named(hex))
        let value = try #require(Int(hex.dropFirst(), radix: 16))
        let given = hue(rgb(value))
        for dark in [false, true] {
            #expect(hueDistance(hue(color.tone(dark: dark).ink), given) <= 30, "\(hex) dark \(dark)")
        }
    }
}
