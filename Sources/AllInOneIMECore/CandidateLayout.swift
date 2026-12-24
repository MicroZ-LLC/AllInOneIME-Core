import Foundation

public enum CandidateLayout {
    public static func flow(_ sizes: [CGSize], spacing: CGFloat, lineSpacing: CGFloat, maxWidth: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }

    public static func row(at point: CGPoint, frames: [CGRect], pickable: [Bool]) -> Int? {
        guard let index = frames.firstIndex(where: { $0.contains(point) }) else { return nil }
        return pickable.indices.contains(index) && pickable[index] ? index : nil
    }

    public static func row(at point: CGPoint, frames: [CGRect], rows: [PanelModel.Row], clicked: Bool) -> Int? {
        row(at: point, frames: frames, pickable: rows.map { $0.pickable || clicked && $0.saysWhy })
    }

    public static func scrollOffset(from current: CGFloat, showing row: CGRect?, top: CGFloat, visible: CGFloat,
                                    overflow: CGFloat) -> CGFloat {
        var shift = current
        if let row {
            if row.maxY - shift > top + visible { shift = row.maxY - top - visible }
            if row.minY - shift < top { shift = row.minY - top }
        }
        return min(max(shift, 0), max(overflow, 0))
    }
}
