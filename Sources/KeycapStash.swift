import AppKit
import Carbon

/// The wheel chooses a destination. The paws must still cross the switch, the
/// lift and the chest in order, even if a trackpad sends a very large delta.
struct KeycapStash {
    static let held = RascalKeycap(center: CGPoint(x: 157.5, y: 97), width: 68, angle: -0.22)
    // Centre of the detachable orange cap (plate 9-55) in the 234 pt desk.
    static let socket = CGPoint(x: 242.15, y: 36.7)
    static let keyWidth: CGFloat = 16
    private static let chest: TimeInterval = 0.94
    private static let pocket: TimeInterval = 1.65
    private var lastWheel: TimeInterval
    private var departure: TimeInterval
    private var target: TimeInterval
    private var direction: CGFloat = 0
    private var demo: Bool

    init(at now: TimeInterval, demo: Bool = false, continuing: DeskScene.Frame? = nil) {
        lastWheel = now
        self.demo = demo
        target = demo ? Self.pocket : Self.chest
        // Map the ordinary theft's recorded reach, click, lift and hold onto
        // the same contacts. An interruption must not reinsert a lifted key.
        let index = (continuing?.stolenKeyProgress ?? 0) * 150
        // The return starts later than halfway: the cap is in the air
        // through frame 128, seated at 133 and released at 139.
        let forward = index < 75 ? index : min(157 - index, (143 - index) * 2.4)
        switch forward {
        case ..<10: departure = 0
        case ..<23: departure = (forward - 10) * 0.27 / 13
        case ..<29: departure = 0.27 + (forward - 23) * 0.15 / 6
        case ..<39: departure = 0.42 + (forward - 29) * 0.38 / 10
        default: departure = min(Self.chest, 0.80 + (forward - 39) * 0.025)
        }
    }

    mutating func scroll(down distance: CGFloat, at now: TimeInterval) {
        let current = position(at: now)
        let reversed = direction * distance < 0
        if demo || reversed || now > returnStart { target = max(Self.chest, current) }
        demo = false
        departure = current
        lastWheel = now
        target = min(Self.pocket, max(Self.chest, target + distance / 180))
        direction = distance > 0 ? 1 : -1
    }

    private var arrival: TimeInterval { lastWheel + abs(target - departure) }
    private var returnStart: TimeInterval { arrival + (demo ? 1.05 : 0.83) }

    func isFinished(at now: TimeInterval) -> Bool {
        now >= returnStart + target
    }

    // Run backwards through the same contacts on release. New wheel input
    // picks up the current phase instead of spawning another cap.
    private func position(at now: TimeInterval) -> TimeInterval {
        if now >= returnStart { return max(0, target - (now - returnStart)) }
        let elapsed = min(abs(target - departure), max(0, now - lastWheel))
        return departure + (target >= departure ? elapsed : -elapsed)
    }

    private static func smooth(_ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    func frame(at now: TimeInterval) -> DeskScene.Frame {
        let phase = position(at: now)
        let reach = Self.smooth(phase / 0.27)
        let press = Self.smooth((phase - 0.26) / 0.075)
        let pry = Self.smooth((phase - 0.33) / 0.09)
        let pop = Self.smooth((phase - 0.42) / 0.10)
        let lift = Self.smooth((phase - 0.51) / 0.41)
        let depth = max(0, (phase - 1.05) / (Self.pocket - 1.05))
        let travel = Self.smooth(depth / 0.72)
        let dip = Self.smooth((depth - 0.48) / 0.52)
        let since = max(0, now - lastWheel)
        let stroke = demo ? 0 : direction * sin(min(1, since / 0.33) * .pi) * exp(-since * 4)
        let squash = 0.9 * dip + 1.65 * max(0, stroke) * dip
        let bagWidth: CGFloat = 38 + squash * 0.65
        // Leave the empty switch visible even with the purse fully open.
        let bag = CGRect(x: 212 - bagWidth * 0.5, y: 24.5,
                         width: bagWidth, height: 30.75 - squash)
        let pocket = CGPoint(x: bag.midX, y: bag.minY + bag.height * 0.42)

        // Press the key down, tip the near edge about the opposite rim, then
        // break contact vertically before drawing the key across the keyboard.
        let held = Self.held
        let loose = CGPoint(x: Self.socket.x - 0.6 * pry - 5 * pop,
                            y: Self.socket.y - 1.7 * press + 3.7 * pry + 15 * pop)
        var center = Self.mix(loose, held.center, lift)
        center.y += 10 * sin(.pi * lift)
        center = Self.mix(center, CGPoint(x: pocket.x, y: 64.6), travel)
        center.y += 4.2 * sin(.pi * travel) - (64.6 - pocket.y) * dip
        let width = Self.keyWidth + (held.width - Self.keyWidth) * lift + (18 - held.width) * travel
        let angle = -0.32 * pry * (1 - lift) + held.angle * lift + 0.29 * travel - 0.32 * dip
        let cap = RascalKeycap(center: center, width: width, angle: angle)
        var frame = DeskScene.Frame(kind: .stash)
        frame.stash = Pose(bag: bag, alpha: Self.smooth((phase - 0.74) / 0.20))
        if press > 0 {
            frame.hiddenKey = kVK_Escape
            frame.rascalCap = cap
            frame.capOpacity = Self.smooth((phase - 0.52) / 0.075)
        }

        // The first paw hooks the left edge and slides around the top. The
        // supporting paw joins only when the cap is within reach of her chest.
        let grasp = Self.smooth((phase - 0.49) / 0.19)
        let brace = Self.smooth((phase - 0.64) / 0.20)
        let release = Self.smooth(depth / 0.55)
        let hook = CGPoint(x: center.x - 8, y: center.y + 7.5 + 1.8 * pry)
        let grip = Self.mix(hook, CGPoint(x: cap.rightContact.x + 5, y: cap.rightContact.y), grasp)
        var right = Self.mix(CGPoint(x: 195, y: 66), grip, reach)
        right.y += 10 * sin(.pi * reach) + 6 * sin(.pi * grasp)
        let lip = CGPoint(x: pocket.x + 2, y: pocket.y + 15 - 2.4 * stroke)
        frame.rightToe = Self.mix(right, lip, Self.smooth((depth - 0.73) / 0.27))
        let rest = CGPoint(x: 133 + 3 * reach, y: 66 - 1.5 * reach)
        let support = CGPoint(x: cap.leftContact.x - 7, y: cap.leftContact.y - 6)
        frame.leftToe = Self.mix(rest, support, brace * (1 - release))
        frame.leftGrip = brace * (1 - release)
        frame.grip = grasp
        let peek = Self.smooth((phase - 0.75) / 0.19) * (1 - travel)
        frame.gaze = CGVector(dx: 0.92 * reach - 1.81 * peek, dy: -0.90 * reach + 0.98 * peek)
        return frame
    }

    private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    struct Pose {
        let bag: CGRect
        let alpha: CGFloat

        // Trace the inner edge of the front brass rim in the purse's original proportions.
        // The cap and the fingertips can pass between this lip and the back of the purse.
        private var front: CGPath {
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: bag.minX + bag.width * x, y: bag.minY + bag.height * y)
            }
            let path = CGMutablePath()
            path.move(to: at(0, 0))
            path.addLine(to: at(0, 0.81))
            path.addLine(to: at(0.157, 0.81))
            path.addCurve(to: at(0.50, 0.626), control1: at(0.161, 0.705), control2: at(0.313, 0.626))
            path.addCurve(to: at(0.847, 0.809), control1: at(0.689, 0.626), control2: at(0.842, 0.707))
            path.addLine(to: at(1, 0.809))
            path.addLine(to: at(1, 0))
            path.closeSubpath()
            return path
        }

        func drawBack(in c: CGContext, bag image: CGImage?) {
            guard alpha > 0 else { return }
            c.saveGState()
            defer { c.restoreGState() }
            c.setAlpha(alpha)
            c.setFillColor(CGColor(gray: 0.12, alpha: 0.19))
            c.fillEllipse(in: CGRect(x: bag.minX + 2, y: bag.minY - 0.65, width: bag.width - 4, height: 3.1))
            if let image {
                c.saveGState()
                c.addRect(bag)
                c.addPath(front)
                c.clip(using: .evenOdd)
                c.draw(image, in: bag)
                c.restoreGState()
            }
        }

        func drawFront(in c: CGContext, bag image: CGImage?) {
            guard let image, alpha > 0 else { return }
            c.saveGState()
            c.setAlpha(alpha)
            c.addPath(front)
            c.clip()
            c.draw(image, in: bag)
            c.restoreGState()
        }
    }
}
