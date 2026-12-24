import Foundation

extension CandidateLayout {
    public static func lines(_ sizes: [CGSize], lines: [Range<Int>], spacing: CGFloat,
                             lineSpacing: CGFloat, maxWidth: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var top: CGFloat = 0
        for line in lines {
            let row = flow(Array(sizes[line.clamped(to: sizes.indices)]), spacing: spacing, lineSpacing: lineSpacing,
                           maxWidth: maxWidth)
            frames += row.map { $0.offsetBy(dx: 0, dy: top) }
            if let bottom = row.map(\.maxY).max() { top += bottom + lineSpacing }
        }
        return frames
    }
}

extension RowMagnification {
    public static func scale(index: Int, highlighted: Double, line: Range<Int>?) -> Double {
        if let line, !line.contains(index) { return 1 }
        return scale(distance: Double(index) - highlighted)
    }
}
