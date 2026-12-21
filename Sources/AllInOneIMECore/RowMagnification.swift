import Foundation

public enum RowMagnification {
    public static let peak: Double = 1.12
    public static let neighbour: Double = 1.04
    public static let reach: Double = 2

    private static let falloff = log(3.0) / log(2.0)

    public static func scale(distance: Double) -> Double {
        let away = abs(distance)
        guard away < reach else { return 1 }
        let along = away / reach
        let bell = (1 + cos(Double.pi * along)) / 2
        return 1 + (peak - 1) * pow(bell, falloff)
    }
}
