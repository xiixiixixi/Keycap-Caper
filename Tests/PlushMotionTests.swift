import Foundation

// Compile with Sources/TypingTempo.swift and Sources/PlushMotion.swift.
@main
struct PlushMotionTests {
    static func main() {
        var pet = PlushMotion()
        var t = 0.0
        var seen: [Int] = []
        var heard: [Int] = []
        pet.begin(5, all: true, now: t)
        for tick in 0..<1600 {
            t = Double(tick) / 36
            let frame = pet.advance(t)
            if seen.last != frame.scene { seen.append(frame.scene) }
            if let i = pet.beat { heard.append(i) }
            precondition((0..<(frame.scene == 0 ? 111 : 150)).contains(frame.index))
        }
        precondition(seen == PlushMotion.order + [0])
        precondition(heard == Array(PlushMotion.beats.indices))
        func type(_ count: Int, interval: Double) {
            for i in 0..<count {
                t += interval
                pet.tap(i.isMultiple(of: 2), now: t)
                _ = pet.advance(t)
            }
        }
        type(10, interval: 0.1)
        precondition(pet.advance(t + 0.05).scene == 1)
        type(12, interval: 0.28)
        precondition(pet.advance(t + 0.05).scene == 0)
        precondition(pet.advance(t + 0.4).scene == 0)
        t += 1
        type(11, interval: 0.1)
        precondition(pet.advance(t + 0.45).scene == 3)
        pet.point(10, moved: true, now: t + 0.48)
        precondition(pet.advance(t + 0.48) == PlushPlate(scene: 0, index: 76))
        t += 1
        type(11, interval: 0.095)
        precondition(pet.advance(t + 0.36).scene == 3)
        pet.point(31, moved: true, now: t + 0.37, wheel: true)
        precondition(pet.advance(t + 0.37) == PlushPlate(scene: 0, index: 97))
        t += 1
        type(10, interval: 0.1)
        precondition(pet.advance(t + 0.45).scene == 3)
        pet.tap(false, now: t + 0.46)
        precondition(pet.advance(t + 0.49).scene == 0)
        pet.begin(5, now: t + 1)
        pet.pause(now: t + 1)
        let still = pet.advance(t + 2)
        precondition(pet.advance(t + 4) == still)
        pet.next(now: t + 4)
        precondition(pet.scene == 1 && !pet.paused)
        print("All eight scenes, tempo, mouse, wheel and playback checks passed.")
    }
}
