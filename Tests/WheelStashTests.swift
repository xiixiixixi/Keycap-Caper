import AppKit
import Carbon

// swiftc Sources/{PetCharacter,PetKeyboard,RascalKeycap,RollingYarn,KeycapStash,DeskScene}.swift Tests/WheelStashTests.swift -o /tmp/WheelStashTests
@main
struct WheelStashTests {
    static func main() {
        let scene = DeskScene()
        func sample(_ t: TimeInterval) -> DeskScene.Frame {
            scene.update(character: .rascal, cursorNear: false, canStartIdle: false, at: t)
            return scene.frame(at: t)!
        }
        func roll(_ amount: CGFloat, _ t: TimeInterval) {
            scene.scroll(down: amount, character: .rascal, at: t)
        }

        for amount: CGFloat in [-180, -1, 1, 180] {
            scene.reset()
            roll(amount, 0)
            var held = false, seated = false
            var last: RascalKeycap?
            let slot = CGPoint(x: 242, y: 37)
            var rises = 0, returns = 0
            for tick in 0...600 {
                let t = Double(tick) / 120
                scene.update(character: .rascal, cursorNear: false, canStartIdle: false, at: t)
                guard let frame = scene.frame(at: t) else {
                    precondition(last == nil && t > 1)
                    break
                }
                precondition(frame.kind == .stash)
                let cap = frame.rascalCap
                precondition((frame.hiddenKey == kVK_Escape) == (cap != nil))
                if let cap {
                    if let last {
                        precondition(distance(last.center, cap.center) < 5)
                    } else {
                        rises += 1
                        precondition(distance(slot, cap.center) < 2)
                        precondition(distance(frame.rightToe!, slot) < 14)
                    }
                    if cap.width > 60 && cap.center.y > 90 { held = true }
                    if held {
                        // Returning should follow the same edge of the board, never
                        // descend onto the keys to the left of the empty socket.
                        if cap.center.y < 56 { precondition(cap.center.x > 234) }
                        if cap.center.y < slot.y - 1 {
                            precondition(abs(cap.center.x - slot.x) < 0.25 && abs(cap.angle) < 0.001)
                            precondition(abs(cap.width - KeycapStash.keyWidth) < 0.01)
                            seated = true
                        }
                    }
                } else if let last {
                    returns += 1
                    precondition(distance(slot, last.center) < 2)
                    precondition(distance(frame.rightToe!, slot) < 14)
                }
                last = cap
            }
            precondition(rises == 1 && returns == 1 && held && seated)
            precondition(scene.frame(at: 5) == nil)
        }
        scene.reset()
        roll(180, 0)
        let pressed = sample(0.33).rascalCap!
        let tipped = sample(0.42).rascalCap!
        let raised = sample(0.52).rascalCap!
        precondition(pressed.center.y < KeycapStash.socket.y && abs(pressed.angle) < 0.02)
        precondition(tipped.angle < -0.2 && tipped.center.y > pressed.center.y)
        precondition(raised.center.y - tipped.center.y > 12 && raised.width < 18)
        let beforeReverse = sample(1.36).rascalCap!
        roll(-180, 1.36)
        precondition(distance(beforeReverse.center, sample(1.36).rascalCap!.center) < 0.01)
        precondition(sample(1.51).rascalCap!.center.x > beforeReverse.center.x)
        let returning = sample(1.85).rascalCap!
        roll(100, 1.85)
        precondition(distance(returning.center, sample(1.85).rascalCap!.center) < 0.01)
        precondition(sample(2.11).hiddenKey == nil)
        scene.reset()
        roll(50, 0)
        precondition(sample(1.0).rascalCap != nil)
        scene.keyDown(isReturn: false, mahjong: false, at: 1.01)
        precondition(scene.frame(at: 1.01) == nil)

        scene.reset()
        for tick in 0...120 {
            let t = Double(tick) / 120
            roll(35, t)
            if t < 0.25 { precondition(sample(t).hiddenKey == nil) }
        }
        precondition(sample(1).rascalCap!.width > 60)
        precondition(sample(1.75).rascalCap!.width > 60)
        for tick in 211...310 {
            let t = Double(tick) / 120
            roll(18, t)
            if t > 2.48 { precondition(sample(t).hiddenKey == nil) }
        }
        // A reversed fling before the paw reaches the key must not skip the lift.
        scene.reset()
        roll(150, 0)
        roll(-140, 0.12)
        precondition(sample(0.95).rascalCap!.width > 60)
        precondition(sample(1.8).hiddenKey == nil)
        for index in [32, 48, 82, 118, 126] {
            scene.preview(.theft, character: .rascal, at: 0)
            let t = Double(index) * 6.1 / 150
            precondition(sample(t).stolenKeyProgress != nil)
            roll(35, t)
            precondition(sample(t).hiddenKey == kVK_Escape)
            precondition(sample(t).rascalCap!.center.y > 49)
        }
        scene.preview(.stash, at: 0)
        precondition(sample(0).hiddenKey == nil && sample(1.7).hiddenKey == kVK_Escape)
        precondition(sample(2.8).hiddenKey == nil)
        scene.reset()
        scene.scroll(down: 80, character: .cat, at: 1)
        precondition(scene.frame(at: 1)?.kind == .yarn)
        print("Wheel pickup, full lift, reversal, interruption, demo, and reseat passed")
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
