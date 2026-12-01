import CoreGraphics

/// Pure positioning math for the indicator pill (spec 02 §4.2). All coordinates are AppKit's
/// bottom-left-origin global screen coordinates; `size` includes the transparent shadow margin.
enum IndicatorLayout {
    /// Transparent room around the pill for its shadow, on every side.
    static let margin: CGFloat = 10
    /// Gap between the cursor and the pill.
    static let cursorOffset: CGFloat = 14

    /// Index of the frame containing `point` (half-open, like `NSMouseInRect(_, _, false)`), or the
    /// nearest frame when none contains it. nil for an empty list.
    static func screenIndex(containing point: CGPoint, frames: [CGRect]) -> Int? {
        if let hit = frames.firstIndex(where: {
            point.x >= $0.minX && point.x < $0.maxX && point.y >= $0.minY && point.y < $0.maxY
        }) {
            return hit
        }
        func distance(_ r: CGRect) -> CGFloat {
            let dx = max(r.minX - point.x, 0, point.x - r.maxX)
            let dy = max(r.minY - point.y, 0, point.y - r.maxY)
            return dx * dx + dy * dy
        }
        return frames.indices.min { distance(frames[$0]) < distance(frames[$1]) }
    }

    /// Window origin for a pill window of `size` anchored at `anchor`, inside `area` (a screen's visibleFrame).
    /// Below the cursor by default; above it when it would run off the bottom.
    static func origin(anchor: CGPoint, size: CGSize, area: CGRect) -> CGPoint {
        var x = anchor.x - margin
        x = min(x, area.maxX - size.width)
        x = max(x, area.minX)

        var y = anchor.y - cursorOffset - size.height + margin
        if y < area.minY {
            y = anchor.y + cursorOffset - margin
        }
        y = min(y, area.maxY - size.height)
        y = max(y, area.minY)
        return CGPoint(x: x, y: y)
    }
}
