import Foundation

// Compile with Sources/TypingTempo.swift and Sources/PlushMotion.swift.
@main
struct PlushMotionTests {
    static func main() {
        var pet = PlushMotion()
        var tempo = TypingTempo()
        var t = 0.0
        func tap(_ right: Bool = false, _ interval: Double = 0.1) {
            t += interval
            tempo.strike(right: right, at: t)
            pet.tap(right, urgency: tempo.pose(at: t).urgency, at: t)
        }
        func plate(_ dt: Double = 0, mouse: Bool = false, reduced: Bool = false) -> PlushPlate {
            pet.desk(at: t + dt, eyes: 22, usingMouse: mouse, reduced: reduced)
        }
        precondition(plate() == PlushPlate(.desk, 22))
        precondition(PlushPlate.eyes(x: -1, y: 1, blink: 0) == 0)
        precondition(PlushPlate.eyes(x: 1, y: -1, blink: 0) == 44)
        precondition(PlushPlate.eyes(x: 1, y: 1, blink: 1) == 49)
        tap()
        precondition(plate(0.065).index == 52)
        tap(true)
        precondition(plate(0.065).index == 60)
        for i in 0..<11 { tap(i.isMultiple(of: 2)) }
        precondition(plate(0.05).pose == .rush)
        precondition(plate(0.42).pose == .pant)
        precondition(plate(0.46, reduced: true).pose == .desk)
        precondition(plate(0.5, mouse: true) == PlushPlate(.props, 22))
        precondition(pet.reach > pet.lean && pet.lean > 0 && pet.reach < 1)
        precondition(plate(1.2, mouse: true).pose == .props && pet.reach == 1 && pet.lean == 1)
        precondition(pet.desk(at: t + 1.25, eyes: 0, usingMouse: true, reduced: false).index == 0)
        precondition(pet.desk(at: t + 1.28, eyes: 44, usingMouse: true, reduced: false).index == 44)
        precondition(pet.desk(at: t + 1.31, eyes: 44, usingMouse: true, reduced: false, press: 1).index == 44)
        precondition(pet.desk(at: t + 1.34, eyes: 49, usingMouse: true, reduced: false).index == 49)
        precondition(!pet.recovering(at: t + 1.2))
        precondition(plate(1.4).pose == .props && pet.reach > 0 && pet.reach < 1)
        precondition(plate(1.6) == PlushPlate(.desk, 22) && pet.lean == 0 && pet.reach == 0)
        precondition(plate(1.7, mouse: true, reduced: true) == PlushPlate(.desk, 88))
        for right in [false, true] {
            var burst = PlushMotion()
            let starts = right ? [84, 92, 100, 109, 75] : [79, 88, 96, 105, 71]
            let ends = right ? [86, 95, 103, 112, 78] : [82, 91, 99, 107, 74]
            for i in 0..<5 {
                let time = 2 * Double(i)
                burst.tap(right, urgency: 1, at: time)
                func sample(_ age: Double) -> PlushPlate {
                    burst.desk(at: time + age, eyes: 22, usingMouse: false, reduced: false)
                }
                precondition(sample(0) == PlushPlate(.rush, starts[i]))
                precondition(sample(0.15) == PlushPlate(.rush, ends[i]))
                precondition(sample(0.17).pose == .pant && sample(0.40).pose == .pant)
            }
        }
        t += 2
        for _ in 0..<14 { tap() }
        for _ in 0..<14 { tap(true, 0.29) }
        precondition(plate(0.05).pose == .desk && plate(0.48).pose == .desk)
        for _ in 0..<14 { tap() }
        precondition(plate(0.5).pose == .pant && plate(5.33).pose == .desk)
        tap(false, 5.4)
        precondition(plate().pose == .desk)
        precondition(PlushMotion.travel(0) == 0 && PlushMotion.travel(-1) == 0)
        precondition(PlushMotion.travel(0.4) == PlushMotion.travel(-0.5))
        precondition(PlushMotion.halfStride == 40)
        for sign: CGFloat in [-1, 1] {
            func position(_ seconds: CGFloat) -> CGFloat {
                238 * PlushMotion.travel(sign * (seconds + 0.25) / PlushMotion.walkDuration)
            }
            precondition(position(0) == 0 && position(5) == 238)
            precondition(abs(position(0.545) - 21) < 0.001)
            precondition(abs(position(1.41) - 65) < 0.001)
            precondition(position(1.92) == position(3.23))
            precondition(abs(position(3.55) - 163) < 0.001)
            precondition(position(5.14) == 238 && position(5.62) == 0)
            precondition(abs(position(5.38) - 119) < 0.001)
            for i in 0..<PlushMotion.walkFrames {
                let phase = (0.25 + (Double(i) + 0.5) / 30) / PlushMotion.walkDuration
                precondition(PlushMotion.walkPlate(sign * phase).index == i)
            }
        }
        for i in 1...150 {
            let a = CGFloat(i - 1) / 150
            let b = CGFloat(i) / 150
            if PlushMotion.strideTime(a) < 5 {
                precondition(PlushMotion.travel(a) <= PlushMotion.travel(b))
            } else {
                precondition(PlushMotion.travel(a) >= PlushMotion.travel(b))
            }
            for pose in [PlushPlate.Pose.rush, .pant, .theft, .mouse, .pounce, .reading, .box, .firefly] {
                let sample = PlushPlate.animated(pose, progress: b)
                precondition((0...149).contains(sample.index))
            }
        }
        let d = PlushMotion.onWindow(elapsed: 5, scrollAge: 0.23, down: true, reduced: false)
        let u = PlushMotion.onWindow(elapsed: 5, scrollAge: 0.23, down: false, reduced: false)
        precondition(d.pose == .reading && u.pose == .reading && d.index != u.index)
        for i in 0...600 {
            let time = Double(i) / 30
            let rest = PlushMotion.onWindow(elapsed: time, scrollAge: .infinity, down: true, reduced: false)
            precondition((70...80).contains(rest.index))
            precondition(PlushMotion.onWindow(elapsed: time, scrollAge: 0, down: true, reduced: false) == rest)
            precondition(PlushMotion.onWindow(elapsed: time, scrollAge: 0.94, down: false, reduced: false) == rest)
        }
        for down in [false, true] {
            var prev = PlushMotion.onWindow(elapsed: 1, scrollAge: 0, down: down, reduced: false)
            for i in 1...60 {
                let age = Double(i) / 60
                let current = PlushMotion.onWindow(elapsed: 1 + age, scrollAge: age, down: down, reduced: false)
                precondition(abs(current.index - prev.index) <= 3)
                if i == 24 { precondition(current.index == (down ? 48 : 106)) }
                precondition(PlushMotion.onWindow(elapsed: 1 + age, scrollAge: age, down: down, reduced: true).index == 0)
                prev = current
            }
        }
        // The same window keeps its rest period across trips to the keyboard.
        var pace = WindowStoryPace()
        precondition(pace.onArrival(at: 10) == 15)
        var end: TimeInterval = 20
        for gap: TimeInterval in [30, 60, 90, 120, 120] {
            let next = pace.afterShow(endingAt: end, automatic: true)
            precondition(next == end + gap)
            precondition(pace.onArrival(at: end + 3.2) == next)
            precondition(pace.onArrival(at: next + 1) == next + 6)
            end = next + 5
        }
        // A requested performance leaves the automatic count alone.
        pace = WindowStoryPace()
        precondition(pace.afterShow(endingAt: 18, automatic: false) == 48)
        precondition(pace.afterShow(endingAt: 53, automatic: true) == 83)
        print("Desktop, paws, tempo, panting, mouse, travel, window and story pacing tests passed.")
    }
}
