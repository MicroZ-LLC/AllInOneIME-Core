import Foundation

public struct IconTone: Equatable, Sendable {
    public var ground, ink: RGB

    public struct RGB: Equatable, Sendable {
        public var red, green, blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        init(_ hex: UInt32) {
            self.init(red: UInt8((hex >> 16) & 0xFF), green: UInt8((hex >> 8) & 0xFF), blue: UInt8(hex & 0xFF))
        }
    }

    public init(ground: RGB, ink: RGB) {
        self.ground = ground
        self.ink = ink
    }
}

extension IconTone {
    private static let leastContrast = 3.0
    private static let darkPanel = RGB(0x1E1E1E)
    private static let darkGroundShare = 0.16

    fileprivate init(ground: RGB, ink: RGB, darkInk: RGB, dark: Bool) {
        let shownInk = dark ? darkInk : ink
        let shownGround = dark ? darkInk.mixed(over: Self.darkPanel, share: Self.darkGroundShare) : ground
        var adjusted = shownInk
        var step = 0.0
        while adjusted.contrast(with: shownGround) < Self.leastContrast, step < 1 {
            step += 0.02
            adjusted = RGB(dark ? 0xFFFFFF : 0x000000).mixed(over: shownInk, share: step)
        }
        self.init(ground: shownGround, ink: adjusted)
    }
}

extension IconTone.RGB {
    fileprivate func mixed(over base: IconTone.RGB, share: Double) -> IconTone.RGB {
        func mix(_ top: UInt8, _ bottom: UInt8) -> UInt8 {
            UInt8((Double(top) * share + Double(bottom) * (1 - share)).rounded())
        }
        return IconTone.RGB(red: mix(red, base.red), green: mix(green, base.green), blue: mix(blue, base.blue))
    }

    private var luminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    fileprivate func contrast(with other: IconTone.RGB) -> Double {
        let (one, two) = (luminance, other.luminance)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    fileprivate var hueAndSaturation: (hue: Double, saturation: Double) {
        let (r, g, b) = (Double(red) / 255, Double(green) / 255, Double(blue) / 255)
        let (high, low) = (max(r, g, b), min(r, g, b))
        let spread = high - low
        guard spread > 0 else { return (0, 0) }
        let sector: Double
        if high == r {
            sector = ((g - b) / spread).truncatingRemainder(dividingBy: 6)
        } else if high == g {
            sector = (b - r) / spread + 2
        } else {
            sector = (r - g) / spread + 4
        }
        return ((sector * 60 + 360).truncatingRemainder(dividingBy: 360), spread / (1 - abs(high + low - 1)))
    }

    fileprivate init(hue: Double, saturation: Double, lightness: Double) {
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        func channel(_ offset: Double) -> UInt8 {
            let k = (offset + hue / 30).truncatingRemainder(dividingBy: 12)
            let value = lightness - chroma / 2 * max(-1, min(k - 3, 9 - k, 1))
            return UInt8((min(max(value, 0), 1) * 255).rounded())
        }
        self.init(red: channel(0), green: channel(8), blue: channel(4))
    }
}

extension IconToken.Color {
    public func tone(dark: Bool) -> IconTone {
        switch self {
        case .blue: return Self.listed(0xE8F0FE, 0x1A73E8, 0x8AB4F8, dark)
        case .red: return Self.listed(0xFCE8E6, 0xD93025, 0xF28B82, dark)
        case .yellow: return Self.listed(0xFEF7E0, 0xC26401, 0xFDD663, dark)
        case .green: return Self.listed(0xE6F4EA, 0x1E8E3E, 0x81C995, dark)
        case .purple: return Self.listed(0xF3E8FD, 0x9334E6, 0xC58AF9, dark)
        case .cyan: return Self.listed(0xE4F7FB, 0x00838F, 0x78D9EC, dark)
        case .orange: return Self.listed(0xFEEFE3, 0xD56E0C, 0xFCAD70, dark)
        case .gray: return Self.listed(0xF1F3F4, 0x5F6368, 0xBDC1C6, dark)
        case .indigo: return Self.listed(0xE8EAF6, 0x3F51B5, 0x9FA8DA, dark)
        case .mint: return Self.listed(0xE3F6F0, 0x00875F, 0x7FD6B8, dark)
        case .teal: return Self.listed(0xE0F2F1, 0x00796B, 0x80CBC4, dark)
        case .pink: return Self.listed(0xFDE7F0, 0xD01884, 0xFF8BCB, dark)
        case .brown: return Self.listed(0xF3ECE8, 0x8D5B42, 0xD2AE9C, dark)
        case let .grayscale(white):
            let level = UInt8((min(max(white, 0), 1) * 255).rounded())
            return Self.derived(IconTone.RGB(red: level, green: level, blue: level), dark: dark)
        case let .rgb(red, green, blue):
            return Self.derived(IconTone.RGB(red: red, green: green, blue: blue), dark: dark)
        }
    }

    private static func listed(_ ground: UInt32, _ ink: UInt32, _ darkInk: UInt32, _ dark: Bool) -> IconTone {
        IconTone(ground: IconTone.RGB(ground), ink: IconTone.RGB(ink), darkInk: IconTone.RGB(darkInk), dark: dark)
    }

    private static func derived(_ color: IconTone.RGB, dark: Bool) -> IconTone {
        let (hue, saturation) = color.hueAndSaturation
        func shade(_ lightness: Double, atMost: Double) -> IconTone.RGB {
            IconTone.RGB(hue: hue, saturation: min(saturation, atMost), lightness: lightness)
        }
        return IconTone(ground: shade(0.95, atMost: 0.8), ink: shade(0.4, atMost: 0.8), darkInk: shade(0.75, atMost: 0.8), dark: dark)
    }
}
