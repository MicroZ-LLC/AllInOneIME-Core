import Foundation

// Arithmetic and conversions that never trap, for numbers from outside the core: a config.json edited by hand, a
// script's header, a provider's answer, a shell's report. Swift traps where a sum leaves Int's range or a Double that
// isn't a whole number in it (NaN, ±infinity, 1e300) is made an Int or a Duration; in an input method that takes the
// user's keyboard down. These hold the result at the ends instead (never wrapping round, which would be a wrong place).

extension Int {
    /// `value` rounded by `rule`, held within Int's range (±infinity at its ends); NaN is 0.
    init(clamping value: Double, rounding rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) {
        let rounded = value.rounded(rule)
        if rounded.isNaN {
            self = 0
        } else if rounded >= 9_223_372_036_854_775_808.0 {  // 2^63, Int.max + 1: the first Double past it
            self = .max
        } else if rounded < -9_223_372_036_854_775_808.0 {
            self = .min
        } else {
            self = Int(rounded)
        }
    }

    /// `self + other`, held at Int's ends where the sum is past them.
    func saturatingAdding(_ other: Int) -> Int {
        let (sum, overflow) = addingReportingOverflow(other)
        return overflow ? (other > 0 ? .max : .min) : sum
    }

    /// `self - other`, held at Int's ends as `saturatingAdding` is.
    func saturatingSubtracting(_ other: Int) -> Int {
        let (difference, overflow) = subtractingReportingOverflow(other)
        return overflow ? (other < 0 ? .max : .min) : difference
    }
}

extension Double {
    /// Itself within `range`; NaN is the range's lower end.
    func held(in range: ClosedRange<Double>) -> Double {
        isNaN ? range.lowerBound : Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

extension TimeInterval {
    /// The longest time a number from outside sets (a script's `timeout`, `statusRefresh` or `queryDelay`, a source's
    /// `refresh`, a wait): a year. Past it a script never times out in practice; a larger one (1e300, "1e999" read as
    /// infinity) can't be made a `Duration` or counted in Int nanoseconds.
    static let longestOutsideTime: TimeInterval = 366 * 86_400
}

extension Duration {
    /// `.seconds(seconds)` held within 0 … `TimeInterval.longestOutsideTime` (NaN: 0).
    static func heldSeconds(_ seconds: Double) -> Duration {
        .seconds(seconds.held(in: 0...TimeInterval.longestOutsideTime))
    }
}
