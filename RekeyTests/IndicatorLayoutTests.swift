import CoreGraphics
import Testing

struct IndicatorLayoutTests {
    let area = CGRect(x: 0, y: 25, width: 1440, height: 850)
    let size = CGSize(width: 220, height: 54)

    @Test func placesBelowCursor() {
        let o = IndicatorLayout.origin(anchor: CGPoint(x: 500, y: 600), size: size, area: area)
        #expect(o.x == 490)
        // top of window = cursor.y - 14 + 10 (margin)
        #expect(o.y == CGFloat(542))
    }

    @Test func flipsAboveNearBottom() {
        let o = IndicatorLayout.origin(anchor: CGPoint(x: 500, y: 40), size: size, area: area)
        #expect(o.y == CGFloat(44))
    }

    @Test func clampsHorizontally() {
        let left = IndicatorLayout.origin(anchor: CGPoint(x: 2, y: 600), size: size, area: area)
        #expect(left.x == 0)
        let right = IndicatorLayout.origin(anchor: CGPoint(x: 1435, y: 600), size: size, area: area)
        #expect(right.x == CGFloat(1220))
    }

    @Test func clampsToTop() {
        let o = IndicatorLayout.origin(anchor: CGPoint(x: 500, y: 874), size: size, area: area)
        #expect(o.y <= area.maxY - size.height)
    }

    @Test func respectsNonZeroOriginScreen() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let o = IndicatorLayout.origin(anchor: CGPoint(x: 1445, y: 100), size: size, area: second)
        #expect(o.x == 1440)
    }

    @Test func picksScreenContainingPoint() {
        let frames = [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 1440, y: -200, width: 1920, height: 1080)]
        #expect(IndicatorLayout.screenIndex(containing: CGPoint(x: 100, y: 100), frames: frames) == 0)
        #expect(IndicatorLayout.screenIndex(containing: CGPoint(x: 1500, y: -100), frames: frames) == 1)
        // shared edge belongs to the right-hand screen (half-open)
        #expect(IndicatorLayout.screenIndex(containing: CGPoint(x: 1440, y: 100), frames: frames) == 1)
    }

    @Test func fallsBackToNearestScreen() {
        let frames = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 500, y: 0, width: 100, height: 100)]
        #expect(IndicatorLayout.screenIndex(containing: CGPoint(x: 450, y: 50), frames: frames) == 1)
        #expect(IndicatorLayout.screenIndex(containing: .zero, frames: []) == nil)
    }
}

struct ResultTitleTests {
    @Test @MainActor func emptyTitleFallsBackToResult() {
        #expect(ResultViewModel.displayTitle("") == "Result")
        #expect(ResultViewModel.displayTitle("  ") == "Result")
        #expect(ResultViewModel.displayTitle("Fix grammar") == "Fix grammar")
    }
}
