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
        precondition(plate(0.5, mouse: true) == PlushPlate(.desk, 88))
        precondition(plate(1.2, mouse: true).pose == .mouse)
        precondition(pet.desk(at: t + 1.25, eyes: 0, usingMouse: true, reduced: false).index == 0)
        precondition(pet.desk(at: t + 1.28, eyes: 44, usingMouse: true, reduced: false).index == 44)
        precondition(pet.desk(at: t + 1.31, eyes: 44, usingMouse: true, reduced: false, press: 1).index == 134)
        precondition(pet.desk(at: t + 1.34, eyes: 49, usingMouse: true, reduced: false).index == 149)
        precondition(!pet.recovering(at: t + 1.2))
        t += 2
        for _ in 0..<14 { tap() }
        for _ in 0..<14 { tap(true, 0.29) }
        precondition(plate(0.05).pose == .desk && plate(0.48).pose == .desk)
        for _ in 0..<14 { tap() }
        precondition(plate(0.5).pose == .pant && plate(5.33).pose == .desk)
        tap(false, 5.4)
        precondition(plate().pose == .desk)
        precondition(PlushMotion.travel(0) == 0 && PlushMotion.travel(-1) == 1)
        precondition(PlushMotion.travel(0.4) == PlushMotion.travel(-0.6))
        for i in 1...150 {
            let a = CGFloat(i - 1) / 150
            let b = CGFloat(i) / 150
            precondition(PlushMotion.travel(a) <= PlushMotion.travel(b))
            for pose in [PlushPlate.Pose.rush, .pant, .theft, .mouse, .pounce, .reading, .box, .firefly] {
                let sample = PlushPlate.animated(pose, progress: b)
                precondition((0...149).contains(sample.index))
            }
        }
        let d = PlushMotion.onWindow(elapsed: 5, scrollAge: 0.23, down: true, reduced: false)
        let u = PlushMotion.onWindow(elapsed: 5, scrollAge: 0.23, down: false, reduced: false)
        precondition(d.pose == .reading && u.pose == .reading && d.index != u.index)
        print("Desktop, paws, tempo, panting, mouse, travel and window tests passed.")
    }
}
