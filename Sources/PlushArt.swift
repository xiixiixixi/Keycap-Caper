import AppKit
import ImageIO

/// The panel, input, timing and hit testing all belong to PetView.
/// Fixed bounds keep the feet, eyes and keyboard in register between poses.
enum PlushArt {
    static let eyes = CGPoint(x: 159, y: 153)
    static let desk = CGRect(x: 43, y: -10, width: 234, height: 234)
    private static let cache: NSCache<NSString, CGImage> = {
        let images = NSCache<NSString, CGImage>()
        images.totalCostLimit = 32 * 1024 * 1024
        return images
    }()

    static func image(_ plate: PlushPlate) -> CGImage? {
        let name = plate.file as NSString
        if let cached = cache.object(forKey: name) { return cached }
        guard let url = Bundle.main.url(forResource: plate.file, withExtension: "webp", subdirectory: "Plush"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0,
                    [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        cache.setObject(image, forKey: name, cost: image.bytesPerRow * image.height)
        return image
    }

    static func draw(_ plate: PlushPlate, in c: CGContext, facingRight: Bool = false, perched: Bool = false) {
        guard let image = image(plate) ?? image(PlushPlate(.desk, 22)) else { return }
        let rect: CGRect
        switch plate.pose {
        case .pounce: rect = CGRect(x: -36, y: 10, width: PlushMotion.walkWidth, height: 190)
        case .reading: rect = CGRect(x: 66, y: PetShelf.pawLine - 76, width: 206, height: 206)
        case .firefly:
            rect = perched ? CGRect(x: 80, y: PetShelf.pawLine - 34, width: 172, height: 172)
                           : desk.offsetBy(dx: 0, dy: -20)
        case .box: rect = desk.offsetBy(dx: 0, dy: -2)
        default: rect = desk
        }
        c.saveGState()
        defer { c.restoreGState() }
        c.interpolationQuality = .high
        if facingRight {
            c.translateBy(x: CatArt.size.width, y: 0)
            c.scaleBy(x: -1, y: 1)
        }
        c.draw(image, in: rect)
    }

    static func drawWalk(phase: CGFloat, in c: CGContext) {
        let direction: CGFloat = phase.sign == .plus ? 1 : -1
        let edge = min(abs(phase), 1 - abs(phase)) * PlushMotion.walkDuration
        if edge < 0.25 {
            // Keep one silhouette throughout the turn. The seated cat
            // looks toward the key and folds down over her front paws.
            let t = min(1, max(0, edge / 0.25))
            let dip = t * t * (3 - 2 * t)
            let offset = direction * (abs(phase) < 0.5 ? -1 : 1) * PlushMotion.halfStride
            let look = PlushPlate.eyes(x: direction * t, y: -t, blink: max(0, 1 - 6 * abs(t - 0.76)))
            let body = PlushPlate(.props, look)
            c.saveGState()
            c.translateBy(x: offset, y: 0)
            c.saveGState()
            c.clip(to: CGRect(x: 0, y: 62.5, width: 320, height: 165))
            c.translateBy(x: 160 + direction * 35 * dip, y: 63 - 30 * dip)
            let scale = 1 - 0.17 * dip
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: -160, y: -63)
            // The seated tail starts on screen right. Tuck the curl behind
            // the rump before the side view reveals it on the walking side.
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: 220, y: 60))
            tail.addCurve(to: CGPoint(x: 224, y: 112),
                          control1: CGPoint(x: 236, y: 81), control2: CGPoint(x: 230, y: 95))
            tail.addLine(to: CGPoint(x: 224, y: 133))
            tail.addLine(to: CGPoint(x: 275, y: 133))
            tail.addLine(to: CGPoint(x: 275, y: 60))
            tail.closeSubpath()
            c.saveGState()
            c.translateBy(x: -45 * dip, y: 6 * dip)
            c.addPath(tail)
            c.clip()
            draw(body, in: c)
            c.restoreGState()
            c.addRect(desk)
            c.addPath(tail)
            c.clip(using: .evenOdd)
            draw(body, in: c)
            c.restoreGState()
            c.saveGState()
            c.clip(to: CGRect(x: 43, y: -10, width: 234, height: 73))
            c.setAlpha(min(1, 3 * (1 - t)))
            draw(body, in: c)
            draw(PlushPlate(.props, 55), in: c)
            c.restoreGState()
            for right in [false, true] {
                let x: CGFloat = (right ? 195 : 133) + direction * 19 * dip
                paw(in: c, right: right, at: CGPoint(x: x, y: 66 - 3 * dip), grip: 0)
            }
            c.restoreGState()
            return
        }
        draw(.animated(.pounce, progress: PlushMotion.strideTime(phase) / 5),
             in: c, facingRight: direction > 0)
    }

    /// For the original interactive props both mitts must straddle the object.
    /// The body, wrists and mitts come from the same desk pose with no baked-in paws.
    static func drawProps(in c: CGContext, gaze: CGVector, blink: CGFloat, pose: PetAffectionPose,
                          scene: DeskScene.Frame?, prop: () -> Void) {
        let look = scene?.gaze ?? pose.gaze ?? gaze
        let eyes = PlushPlate.eyes(x: look.dx, y: look.dy, blink: max(blink, pose.blink))
        draw(PlushPlate(.props, eyes), in: c)
        if scene?.hiddenKey == nil { draw(PlushPlate(.props, 55), in: c) }
        c.saveGState()
        c.interpolationQuality = .high
        let left = contact(scene?.leftToe ?? pose.leftToe, right: false, aligned: scene?.kind == .stash)
        let right = contact(scene?.rightToe ?? pose.rightToe, right: true, aligned: scene?.kind == .stash)
        wrist(in: c, right: false, to: left)
        wrist(in: c, right: true, to: right)
        // Lift the exact orange cap from the desk. Only once it's clear of
        // the switch do we turn it toward the viewer and reveal its legend.
        if let scene, scene.kind == .stash, let cap = scene.rascalCap,
           scene.capOpacity < 1 {
            c.saveGState()
            c.translateBy(x: cap.center.x, y: cap.center.y)
            c.rotate(by: cap.angle)
            c.scaleBy(x: cap.width / KeycapStash.keyWidth, y: cap.width / KeycapStash.keyWidth)
            c.translateBy(x: -KeycapStash.socket.x, y: -KeycapStash.socket.y)
            c.setAlpha(1 - scene.capOpacity)
            draw(PlushPlate(.props, 55), in: c)
            c.restoreGState()
        }
        scene?.draw(in: c)
        prop()
        paw(in: c, right: false, at: left, grip: scene?.leftGrip ?? 0)
        paw(in: c, right: true, at: right, grip: scene?.grip ?? 0)
        c.restoreGState()
    }

    private static func contact(_ point: CGPoint?, right: Bool, aligned: Bool) -> CGPoint {
        if aligned, let point { return point }
        let rest = CGPoint(x: right ? 182 : 133, y: 51)
        let point = point ?? rest
        let blend = max(0, 1 - hypot(point.x - rest.x, point.y - rest.y) / 25)
        return CGPoint(x: point.x + (right ? 13 : 0) * blend, y: point.y + 4 + 11 * blend)
    }

    static func wrist(in c: CGContext, right: Bool, to point: CGPoint) {
        let anchor = CGPoint(x: right ? 195 : 119, y: 99)
        let length = hypot(point.x - anchor.x, point.y - anchor.y)
        guard length > 9, let wrist = image(PlushPlate(.props, right ? 51 : 50)) else { return }
        let rotation = atan2(point.x - anchor.x, anchor.y - point.y) - (right ? 0.02 : 0.42)
        c.saveGState()
        c.translateBy(x: point.x, y: point.y)
        c.rotate(by: rotation)
        c.scaleBy(x: 1, y: min(1.36, 0.56 + length / 76))
        c.draw(wrist, in: desk.offsetBy(dx: right ? -195 : -133, dy: -66))
        c.restoreGState()
    }

    static func paw(in c: CGContext, right: Bool, at point: CGPoint, grip: CGFloat) {
        let closed = grip > 0.55
        guard let hand = image(PlushPlate(.props, closed ? 54 : (right ? 53 : 52))) else { return }
        c.saveGState()
        c.translateBy(x: point.x, y: point.y)
        if closed && !right { c.scaleBy(x: -1, y: 1) }
        c.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: CGColor(gray: 0, alpha: 0.28))
        c.draw(hand, in: desk.offsetBy(dx: closed ? -204 : (right ? -195 : -133), dy: closed ? -101 : -66))
        c.restoreGState()
    }
}
