import Foundation

public enum RowMagnification {
    public static let peak: Double = 1.12
    public static let neighbour: Double = 1.06
    public static let nextNeighbour: Double = 1.02
    public static let reach: Double = 3

    private static let knots: [(rise: Double, slope: Double)] = [
        (peak - 1, 0), (neighbour - 1, -0.05), (nextNeighbour - 1, -0.03), (0, 0),
    ]

    public static func scale(distance: Double) -> Double {
        let away = abs(distance)
        guard away < reach else { return 1 }
        let index = Int(away)
        let along = away - Double(index)
        let (from, to) = (knots[index], knots[index + 1])
        let squared = along * along
        let cubed = squared * along
        let rise =
            (2 * cubed - 3 * squared + 1) * from.rise + (cubed - 2 * squared + along) * from.slope
            + (3 * squared - 2 * cubed) * to.rise + (cubed - squared) * to.slope
        return 1 + rise
    }
}
