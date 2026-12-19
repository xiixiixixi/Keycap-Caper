import Foundation

// Pure screen geometry, no browser or visible panel required.
@main
struct ReadingCornerTests {
    static func main() {
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let secondary = CGRect(x: -1280, y: 140, width: 1280, height: 800)
        func check(_ window: CGRect, on screen: CGRect, left: CGPoint, right: CGPoint,
                   initial: ReadingCorner = .right) {
            let screens = [main, secondary]
            func drop(_ origin: CGPoint) -> ReadingCorner? {
                PetShelf.droppedCorner(origin: origin, window: window, screens: screens)
            }
            let original = PetShelf.readingOrigin(window: window, screens: screens)
            precondition(original == (initial == .left ? left : right))
            for corner in [ReadingCorner.left, .right] {
                let spot = PetShelf.readingOrigin(window: window, screens: screens, corner: corner)!
                precondition(spot == (corner == .left ? left : right))
                precondition(screen.contains(PetShelf.readingBody.offsetBy(dx: spot.x, dy: spot.y)))
                precondition(drop(spot) == corner)
                precondition(drop(CGPoint(x: spot.x + 20, y: spot.y + 16)) == corner)
                precondition(drop(CGPoint(x: spot.x, y: spot.y + 120)) == nil)
            }
            precondition(drop(CGPoint(x: (left.x + right.x) / 2, y: left.y)) == nil)
        }

        // Fill the screen, sit above the top edge, or use an available outer side.
        check(main, on: main, left: CGPoint(x: -48, y: -5), right: CGPoint(x: 1148, y: -5))
        check(CGRect(x: 200, y: 100, width: 900, height: 500), on: main,
              left: CGPoint(x: 152, y: 540), right: CGPoint(x: 808, y: 540))
        check(CGRect(x: 300, y: 80, width: 820, height: 820), on: main,
              left: CGPoint(x: 31, y: 44), right: CGPoint(x: 1049, y: 44))
        check(CGRect(x: 300, y: 80, width: 1140, height: 820), on: main,
              left: CGPoint(x: 31, y: 44), right: CGPoint(x: 1148, y: 30), initial: .left)
        check(CGRect(x: 0, y: 80, width: 1140, height: 820), on: main,
              left: CGPoint(x: -48, y: 30), right: CGPoint(x: 1069, y: 44))

        // Most of the window is on the left display. Another display must not catch the drag.
        let spanning = CGRect(x: -990, y: 140, width: 1200, height: 800)
        check(spanning, on: secondary, left: CGPoint(x: -1259, y: 135),
              right: CGPoint(x: -292, y: 135), initial: .left)
        precondition(PetShelf.droppedCorner(origin: CGPoint(x: 1148, y: -5),
                                            window: spanning, screens: [main, secondary]) == nil)
        // Even a narrow window needs a region between targets that still means "desk".
        check(CGRect(x: 220, y: 100, width: 320, height: 500), on: main,
              left: CGPoint(x: 172, y: 540), right: CGPoint(x: 248, y: 540))
        // A previously chosen side must not cross the other when the window shrinks.
        for narrow in [CGRect(x: 220, y: 100, width: 220, height: 500),
                       CGRect(x: 220, y: 100, width: 244, height: 500),
                       CGRect(x: 1260, y: 100, width: 600, height: 500)] {
            let left = PetShelf.readingOrigin(window: narrow, screens: [main], corner: .left)!
            precondition(left == PetShelf.readingOrigin(window: narrow, screens: [main], corner: .right))
            precondition(main.contains(PetShelf.readingBody.offsetBy(dx: left.x, dy: left.y)))
            precondition(PetShelf.droppedCorner(origin: left, window: narrow, screens: [main]) == nil)
        }
        for hidden in [CGRect(x: 1300, y: 200, width: 500, height: 300),
                       CGRect(x: 90, y: 850, width: 500, height: 300),
                       main.offsetBy(dx: 1440, dy: 0)] {
            precondition(PetShelf.readingOrigin(window: hidden, screens: [main], corner: .left) == nil)
            precondition(PetShelf.droppedCorner(origin: .zero, window: hidden, screens: [main]) == nil)
        }
        precondition(PetShelf.readingOrigin(window: main, screens: [], corner: .right) == nil)
        print("Reading corners, drag tolerance, clipped and multi-display windows passed.")
    }
}
