import Foundation

/// Keep the current window's quiet time even when a keystroke briefly
/// takes the cat back to the desk. Only automatic stories lengthen the rest.
struct WindowStoryPace {
    private var rest: TimeInterval = 0
    private var earliestStart = -TimeInterval.infinity

    func onArrival(at now: TimeInterval) -> TimeInterval {
        max(now + 5, earliestStart)
    }

    mutating func afterShow(endingAt end: TimeInterval, automatic: Bool) -> TimeInterval {
        if automatic { rest = min(120, rest + 30) }
        earliestStart = end + max(30, rest)
        return earliestStart
    }
}

/// Each pose is a frame of the same companion, sampled by the desktop timer.
struct PlushPlate: Equatable {
    enum Pose: Int {
        case desk, rush, mouse, pant, theft, pounce, reading, box, firefly, props
    }
    let pose: Pose
    let index: Int
    var file: String { "\(pose.rawValue)-\(index)" }

    init(_ pose: Pose, _ index: Int) {
        self.pose = pose
        self.index = index
    }

    static func animated(_ pose: Pose, progress: Double) -> Self {
        Self(pose, min(149, max(0, Int(progress * 150))))
    }

    static func eyes(x: CGFloat, y: CGFloat, blink: CGFloat) -> Int {
        if blink > 0.10 { return 45 + Int((4 * min(1, blink)).rounded()) }
        let column = Int((4 + 4 * min(1, max(-1, x))).rounded())
        let row = Int((2 - 2 * min(1, max(-1, y))).rounded())
        return row * 9 + column
    }
}

struct PlushMotion {
    private var lastKey = -Double.infinity
    private var right = false
    private var fast = false
    private var strike = 0
    private var lastMouseSample: Double?
    private(set) var reach: CGFloat = 0
    private(set) var lean: CGFloat = 0
    private static let pantStart = 0.16

    // First and last frame of each rebound. The very next frame belongs to
    // the OTHER paw, even when the user has stopped typing.
    private static let leftHits = [(71, 74), (79, 82), (88, 91), (96, 99), (105, 107)]
    private static let rightHits = [(75, 78), (84, 86), (92, 95), (100, 103), (109, 112)]

    mutating func tap(_ right: Bool, urgency: CGFloat, at now: Double) {
        if now - lastKey > 0.46 || urgency < 0.16 { fast = false }
        if urgency > 0.27 { fast = true }
        lastKey = now
        self.right = right
        strike = (strike + 1) % 5
        lastMouseSample = nil
        reach = 0
        lean = 0
    }

    func recovering(at now: Double) -> Bool {
        fast && now - lastKey < Self.pantStart + 5
    }

    mutating func desk(at now: Double, eyes: Int, usingMouse: Bool, reduced: Bool,
                       press: CGFloat = 0) -> PlushPlate {
        let age = now - lastKey
        let moving = usingMouse && age > 0.12
        if moving { fast = false }
        if reduced {
            lastMouseSample = nil
            reach = 0
            lean = 0
            if moving { return PlushPlate(.desk, eyes < 45 ? 66 + eyes : 88) }
        } else if moving || reach > 0 || lean > 0 {
            let dt = max(0, now - (lastMouseSample ?? now - 1 / 36))
            lastMouseSample = now
            // The shoulder follows the paw. Reverse in place on short pauses.
            let speed = press > 0.25 ? 10.0 : 7.5
            reach = min(1, max(0, reach + dt * (moving ? speed : -5.5)))
            lean = min(1, max(0, lean + dt * (moving ? 2.2 : -5.5)))
            if reach > 0 || lean > 0 {
                return PlushPlate(.props, eyes)
            }
            lastMouseSample = nil
        }
        if !reduced && recovering(at: now) {
            if age >= Self.pantStart { return .animated(.pant, progress: (age - Self.pantStart) / 5) }
            let hit = (right ? Self.rightHits : Self.leftHits)[strike]
            return PlushPlate(.rush, min(hit.1, hit.0 + Int(max(0, age) * 30)))
        }
        if age >= 0 && age < 0.23 {
            return PlushPlate(.desk, (right ? 58 : 50) + (reduced ? 2 : min(7, Int(age * 33))))
        }
        return PlushPlate(.desk, eyes)
    }

    static func onWindow(elapsed: Double, scrollAge: Double, down: Bool, reduced: Bool) -> PlushPlate {
        if reduced { return PlushPlate(.reading, 0) }
        // The middle of the recording has both paws on the sill. Keep the tail
        // moving here without replaying either swipe while the page is still.
        let rest = 76 + 4*sin(max(0, elapsed) * 1.5)
        guard (0..<0.94).contains(scrollAge) else { return PlushPlate(.reading, Int(rest.rounded())) }
        // Move out from the current resting frame, then retrace the same limb
        // all the way back. Neither end of a swipe cuts to an unrelated pose.
        let reach = min(1, scrollAge / 0.36, (0.94 - scrollAge) / 0.45)
        let weight = reach*reach*(3 - 2*reach)
        let frame = rest + ((down ? 48 : 106) - rest)*weight
        return PlushPlate(.reading, Int(frame.rounded()))
    }

    // The stride spans 238 units on the 1252-wide stage. Round both ends
    // equally, since the panel origin is snapped to whole screen points.
    static let walkWidth: CGFloat = 380
    static let halfStride = (238 * 1.095 * walkWidth / 1252 / 2).rounded()
    // The original 150 frames end on the key. Another 24 show the cat
    // springing back onto the same four marks she started from.
    static let walkFrames = 174
    static let walkDuration = Double(walkFrames) / 30 + 0.5

    // A quarter second on either side lets her duck and sit back up.
    static func strideTime(_ progress: CGFloat) -> CGFloat {
        min(walkDuration - 0.5, max(0, abs(progress) * walkDuration - 0.25))
    }

    static func walkPlate(_ progress: CGFloat) -> PlushPlate {
        PlushPlate(.pounce, min(walkFrames - 1, Int(strideTime(progress) * 30)))
    }

    // Only a drag needs the cat's instantaneous position. Every other
    // interruption restores the original desk, even halfway through a hop.
    static func travel(_ progress: CGFloat) -> CGFloat {
        let time = strideTime(progress)
        func step(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            let t = min(1, max(0, (time - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        if time >= 5 { return 1 - step(5.14, 5.62) }
        return (42 * step(0.12, 0.97) + 46 * step(0.90, 1.92) + 150 * step(3.23, 3.87)) / 238
    }
}
