import Foundation

enum ReadingCorner { case left, right }

extension PetShelf {
    /// With no chosen side, keep the original top, outside-right, outside-left,
    /// bottom-right order. An explicit choice must never cross to the other side.
    static func readingOrigin(window: CGRect, screens: [CGRect], corner: ReadingCorner?) -> CGPoint? {
        guard let screen = area(for: window, in: screens) else { return nil }
        let shown = screen.intersection(window)
        guard !shown.isNull, shown.width >= 180, shown.height >= 100 else { return nil }
        let body = readingBody
        let feetAtTop = window.maxY - pawLine
        // If both margins no longer fit, center a remembered side until the
        // window widens. Keeping the full inset would swap left and right.
        let inset: CGFloat = corner == nil ? 16 : min(16, (shown.width - body.width) / 2)
        let insideX = corner == .left ? shown.minX + inset - body.minX : shown.maxX - inset - body.maxX
        let origin: CGPoint
        if feetAtTop + body.maxY <= screen.maxY {
            origin = CGPoint(x: insideX, y: feetAtTop)
        } else if corner != .left && window.maxX + body.width - 7 < screen.maxX {
            origin = CGPoint(x: window.maxX - body.minX - 7, y: shown.minY + 24 - pawLine)
        } else if corner != .right && window.minX - body.width + 7 > screen.minX {
            origin = CGPoint(x: window.minX - body.maxX + 7, y: shown.minY + 24 - pawLine)
        } else {
            origin = CGPoint(x: insideX, y: shown.minY + 10 - pawLine)
        }
        return clamp(origin, body: body, to: screen)
    }

    /// Compare the panel origin, not the pointer: the user may grab any part of
    /// the cat. Leave a gap even between close targets so a desk drop stays free.
    static func droppedCorner(origin: CGPoint, window: CGRect, screens: [CGRect]) -> ReadingCorner? {
        guard let left = readingOrigin(window: window, screens: screens, corner: .left),
              let right = readingOrigin(window: window, screens: screens, corner: .right),
              right.x > left.x else { return nil }
        let tolerance = min(64, (right.x - left.x) / 3)
        func near(_ spot: CGPoint) -> Bool {
            abs(origin.x - spot.x) <= tolerance && abs(origin.y - spot.y) <= 56
        }
        if near(left) { return .left }
        if near(right) { return .right }
        return nil
    }
}
