import Foundation

extension InlineAnswer {
    struct Unit: Sendable {
        struct Frame: Sendable {
            var before: String
            var after: String
        }

        var names: [String] = []
        var spacedNames: [String] = []
        var symbols: [String] = []
        var spacedSymbols: [String] = []
        var frames: [Frame] = []
        var target: Words
        var factor: Double
        var zero: Double = 0
        var added: Double = 0
        var isMetric = false
        var isTemperature = false

        func converted(_ value: Double) -> Double { (value - zero) * factor + added }
    }

    static let usCustomaryRegions: Set<String> = ["US", "LR", "MM"]

    static let units = customaryUnits + metricUnits

    private static let customaryUnits = [
        Unit(names: ["miles", "mile", "英里"], target: Words("km", "公里"), factor: 1.609344),
        Unit(names: ["feet", "foot", "ft", "英尺", "英呎"], target: Words("m", "米", "公尺"), factor: 0.3048),
        Unit(names: ["inches", "inch", "英寸", "英吋"], target: Words("cm", "厘米", "公分"), factor: 2.54),
        Unit(names: ["yards", "yard", "yd"], target: Words("m", "米", "公尺"), factor: 0.9144),
        Unit(names: ["pounds", "pound", "lbs", "lb", "磅"], target: Words("kg", "公斤"), factor: 0.45359237),
        Unit(names: ["ounces", "ounce", "oz", "盎司"], target: Words("g", "克", "公克"), factor: 28.349523125),
        Unit(names: ["gallons", "gallon", "gal", "加仑", "加侖"], target: Words("L", "升", "公升"), factor: 3.785411784),
        Unit(names: ["mph"], target: Words("km/h", "公里/小时", "公里/小時"), factor: 1.609344),
        Unit(
            names: ["square feet", "square foot", "sq ft", "sqft", "ft²", "平方英尺", "平方英呎"],
            target: Words("m²", "平方米", "平方公尺"), factor: 0.09290304),
        Unit(
            names: ["degrees fahrenheit", "华氏度", "華氏度"], symbols: ["°F", "℉"],
            frames: [.init(before: "华氏", after: "度"), .init(before: "華氏", after: "度")],
            target: Words("°C", "°C"), factor: 5.0 / 9, zero: 32, isTemperature: true),
    ]

    private static let metricUnits = [
        Unit(
            names: ["km", "kilometers", "kilometer", "kilometres", "kilometre"], target: Words("miles", "英里"),
            factor: 1 / 1.609344, isMetric: true),
        Unit(
            names: ["meters", "meter", "metres", "metre"], spacedNames: ["m"], target: Words("ft", "英尺"), factor: 1 / 0.3048, isMetric: true
        ),
        Unit(
            names: ["cm", "centimeters", "centimeter", "centimetres", "centimetre"], target: Words("in", "英寸"),
            factor: 1 / 2.54, isMetric: true),
        Unit(names: ["kg", "kilograms", "kilogram"], target: Words("lb", "磅"), factor: 1 / 0.45359237, isMetric: true),
        Unit(
            names: ["liters", "liter", "litres", "litre"], symbols: ["L"], target: Words("gal", "加仑", "加侖"),
            factor: 1 / 3.785411784, isMetric: true),
        Unit(
            names: ["degrees celsius"], symbols: ["°C", "℃"], target: Words("°F", "°F"), factor: 9.0 / 5, added: 32,
            isMetric: true, isTemperature: true),
    ]
}
