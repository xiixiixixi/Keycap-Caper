import Foundation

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
    private var usingMouseSince: Double?
    private var direction = 22

    mutating func tap(_ right: Bool, urgency: CGFloat, at now: Double) {
        if now - lastKey > 0.46 || urgency < 0.16 { fast = false }
        if urgency > 0.27 { fast = true }
        lastKey = now
        self.right = right
        strike = (strike + 1) % 5
        usingMouseSince = nil
    }

    func recovering(at now: Double) -> Bool {
        fast && now - lastKey < 5.32
    }

    mutating func desk(at now: Double, eyes: Int, usingMouse: Bool, reduced: Bool,
                       press: CGFloat = 0) -> PlushPlate {
        let age = now - lastKey
        if eyes < 45 { direction = eyes }
        if usingMouse && age > 0.12 {
            fast = false
            if usingMouseSince == nil { usingMouseSince = now }
            let elapsed = now - (usingMouseSince ?? now)
            if !reduced && (elapsed > 0.66 || press > 0.25) {
                // The tilted pose follows the same 9×5 aim grid at three click depths.
                if eyes >= 45 {
                    return PlushPlate(.mouse, 135 + direction % 9 / 3 * 5 + eyes - 45)
                }
                let depth = Int((2 * min(1, max(0, press))).rounded())
                return PlushPlate(.mouse, direction + 45 * depth)
            }
            return PlushPlate(.desk, 66 + direction)
        }
        usingMouseSince = nil
        if !reduced && recovering(at: now) {
            if age >= 0.32 { return .animated(.pant, progress: (age - 0.32) / 5) }
            // Strikes alternate in the original recording. Select the hand for this key.
            let contact = 2.38 + 0.28 * Double(strike) + (right ? 0.14 : 0)
            return PlushPlate(.rush, Int((contact + min(0.12, max(0, age))) * 30))
        }
        if age >= 0 && age < 0.23 {
            return PlushPlate(.desk, (right ? 58 : 50) + (reduced ? 2 : min(7, Int(age * 33))))
        }
        return PlushPlate(.desk, eyes)
    }

    static func onWindow(elapsed: Double, scrollAge: Double, down: Bool, reduced: Bool) -> PlushPlate {
        if reduced { return PlushPlate(.reading, 0) }
        // One short swipe in response to a page turn, then rest on the sill.
        if (0..<0.94).contains(scrollAge) {
            return .animated(.reading, progress: ((down ? 1.12 : 3.16) + scrollAge) / 5)
        }
        let cycle = max(0, elapsed).truncatingRemainder(dividingBy: 18)
        return .animated(.reading, progress: min(1, cycle / 5))
    }

    // The cap is fixed to the ground in the animation. Move the desk only once,
    // using the actual displacement of the cat when an action interrupts the leap.
    static func travel(_ progress: CGFloat) -> CGFloat {
        func step(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            let t = min(1, max(0, (abs(progress) * 5 - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        return (27 * step(0.14, 0.84) + 32 * step(0.87, 1.88) + 179 * step(3.291, 3.836)) / 238
    }
}
