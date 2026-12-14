import AppKit

/// Keep the keyboard, mouse and toes in desk coordinates while the shoulders move.
enum PlushDesk {
    static func draw(_ plate: PlushPlate, motion: PlushMotion, offset: CGVector,
                     press: CGFloat, in c: CGContext) {
        if plate.pose == .props {
            mouse(plate, motion: motion, offset: offset, press: press, in: c)
        } else if plate.pose == .pant && plate.index < 6 {
            // Start the inhale at the height of the last strike. The paws
            // stay planted as the chest rises into the recorded breathing.
            let rise = smooth(CGFloat(plate.index) / 6)
            c.saveGState()
            c.clip(to: CGRect(x: 43, y: -10, width: 234, height: 73))
            PlushArt.draw(PlushPlate(.props, 22), in: c)
            PlushArt.draw(PlushPlate(.props, 55), in: c)
            c.restoreGState()
            c.saveGState()
            c.clip(to: CGRect(x: 43, y: 62.5, width: 234, height: 165))
            c.translateBy(x: 0, y: -23 * (1 - rise))
            PlushArt.draw(plate, in: c)
            c.restoreGState()
            PlushArt.paw(in: c, right: false, at: CGPoint(x: 133, y: 66), grip: 0)
            PlushArt.paw(in: c, right: true, at: CGPoint(x: 195, y: 66), grip: 0)
        } else {
            PlushArt.draw(plate, in: c)
        }
    }

    private static func smooth(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }

    private static func mouse(_ plate: PlushPlate, motion: PlushMotion, offset: CGVector,
                              press: CGFloat, in c: CGContext) {
        let reach = smooth(motion.reach)
        let lean = smooth(motion.lean)
        let contact = max(0, (reach - 0.70) / 0.30)
        let click = contact * press
        let dx = min(2.5, offset.dx) * contact
        let dy = offset.dy * contact

        // The gap between the mouse and case slopes with the keyboard.
        // Keep one copy of the mouse, carried by the same contact as the paw.
        let device = CGMutablePath()
        device.addLines(between: [CGPoint(x: 43, y: 62.5), CGPoint(x: 94, y: 62.5),
                                  CGPoint(x: 94, y: 54), CGPoint(x: 92, y: 47),
                                  CGPoint(x: 88, y: 38), CGPoint(x: 84, y: 34),
                                  CGPoint(x: 84, y: 28), CGPoint(x: 43, y: 28)])
        device.closeSubpath()
        c.saveGState()
        c.addRect(CGRect(x: 43, y: -10, width: 234, height: 73))
        c.addPath(device)
        c.clip(using: .evenOdd)
        PlushArt.draw(plate, in: c)
        c.restoreGState()
        PlushArt.draw(PlushPlate(.props, 55), in: c)
        c.saveGState()
        c.translateBy(x: dx, y: dy)
        c.addPath(device)
        c.clip()
        PlushArt.draw(plate, in: c)
        c.restoreGState()

        // Tip towards the cursor about the shoulders, behind the desk edge.
        c.saveGState()
        c.clip(to: CGRect(x: 43, y: 62.5, width: 234, height: 165))
        c.translateBy(x: 160 - 18 * lean, y: 97 - 13 * lean - 1.5 * click)
        c.rotate(by: -0.045 * lean)
        c.translateBy(x: -160, y: -97)
        PlushArt.draw(plate, in: c)
        c.restoreGState()

        let left = CGPoint(x: 133 - 57 * reach + dx,
                           y: 66 + 12 * sin(.pi * reach) - 1.5 * reach + dy - 3.5 * click)
        let right = CGPoint(x: 195 - 15 * lean, y: 66 + 1.5 * sin(.pi * lean))
        PlushArt.wrist(in: c, right: false, to: left)
        PlushArt.wrist(in: c, right: true, to: right)
        PlushArt.paw(in: c, right: false, at: left, grip: 0)
        PlushArt.paw(in: c, right: true, at: right, grip: 0)
    }
}
