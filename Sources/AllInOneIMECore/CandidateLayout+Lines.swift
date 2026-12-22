import Foundation

extension CandidateLayout {
    public static func lines(_ sizes: [CGSize], lines: [Range<Int>], spacing: CGFloat,
                             lineSpacing: CGFloat, maxWidth: CGFloat) -> [CGRect] { [] }
}

extension RowMagnification {
    public static func scale(index: Int, highlighted: Double, line: Range<Int>?) -> Double { 1 }
}
