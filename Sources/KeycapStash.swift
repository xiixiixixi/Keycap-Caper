import AppKit
import Carbon

/// Each wheel gesture borrows one key. Even a continuous stream of trackpad
/// events must let it return to the switch before another pickup can begin.
struct KeycapStash {
    static let held = RascalKeycap(center: CGPoint(x: 157.5, y: 97), width: 68, angle: -0.22)
    // Centre of the detachable orange cap (plate 9-55) in the 234 pt desk.
    static let socket = CGPoint(x: 242.15, y: 36.7)
    static let keyWidth: CGFloat = 16
    private static let chest: TimeInterval = 0.94
    private let arrival: TimeInterval
    private var returnStart: TimeInterval
    private var firstDown: Bool?

    init(at now: TimeInterval, demo: Bool = false, continuing: DeskScene.Frame? = nil) {
        let departure: TimeInterval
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
        arrival = now + Self.chest - departure
        returnStart = arrival + (demo ? 1.05 : 0.83)
    }

    mutating func scroll(down distance: CGFloat, at now: TimeInterval) {
        let down = distance > 0
        if let firstDown {
            // Turning the wheel back ends the hug early. Don't jump past the lift.
            if firstDown != down { returnStart = min(returnStart, max(arrival + 0.06, now)) }
        } else {
            firstDown = down
        }
    }

    func isFinished(at now: TimeInterval) -> Bool {
        now >= returnStart + Self.chest
    }

    private static func smooth(_ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    func frame(at now: TimeInterval) -> DeskScene.Frame {
        let returning = now >= returnStart
        let phase = Self.chest - max(0, arrival - now, now - returnStart)
        let reach = Self.smooth(phase / 0.27)
        let press = Self.smooth((phase - 0.26) / 0.075)
        // On the way down, level the cap while it is still above the switch.
        // The last few points are a straight push followed by spring travel.
        let pry = returning ? Self.smooth((phase - 0.44) / 0.08) : Self.smooth((phase - 0.33) / 0.09)
        let pop = returning ? Self.smooth((phase - 0.37) / 0.15) : Self.smooth((phase - 0.42) / 0.10)
        let lift = Self.smooth((phase - 0.51) / 0.41)

        // Press the key down, tip the near edge about the opposite rim, then
        // break contact vertically before drawing the key across the keyboard.
        let held = Self.held
        let loose = CGPoint(x: Self.socket.x - 0.6 * pry - 5 * pop,
                            y: Self.socket.y - 1.7 * press + 3.7 * pry + 15 * pop)
        var center = Self.mix(loose, held.center, lift)
        center.y += 10 * sin(.pi * lift)
        let width = Self.keyWidth + (held.width - Self.keyWidth) * lift
        let angle = -0.32 * pry * (1 - lift) + held.angle * lift
        let cap = RascalKeycap(center: center, width: width, angle: angle)
        var frame = DeskScene.Frame(kind: .stash)
        if press > 0 {
            frame.hiddenKey = kVK_Escape
            frame.rascalCap = cap
            frame.capOpacity = Self.smooth((phase - 0.52) / 0.075)
        }

        // The first paw hooks the left edge and slides around the top. The
        // supporting paw joins only when the cap is within reach of her chest.
        let grasp = Self.smooth((phase - 0.49) / 0.19)
        let brace = Self.smooth((phase - 0.64) / 0.20)
        let hook = CGPoint(x: center.x - 8, y: center.y + 7.5 + 1.8 * pry)
        let grip = Self.mix(hook, CGPoint(x: cap.rightContact.x + 5, y: cap.rightContact.y), grasp)
        var right = Self.mix(CGPoint(x: 195, y: 66), grip, reach)
        right.y += 10 * sin(.pi * reach) + 6 * sin(.pi * grasp)
        frame.rightToe = right
        let rest = CGPoint(x: 133 + 3 * reach, y: 66 - 1.5 * reach)
        let support = CGPoint(x: cap.leftContact.x - 7, y: cap.leftContact.y - 6)
        frame.leftToe = Self.mix(rest, support, brace)
        frame.leftGrip = brace
        frame.grip = grasp
        let peek = Self.smooth((phase - 0.75) / 0.19)
        frame.gaze = CGVector(dx: 0.92 * reach - 1.81 * peek, dy: -0.90 * reach + 0.98 * peek)
        return frame
    }

    private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}
