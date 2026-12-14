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
        case .pounce: rect = CGRect(x: -36, y: 10, width: 380, height: 190)
        case .reading: rect = CGRect(x: 66, y: PetShelf.pawLine - 76, width: 206, height: 206)
        case .firefly: rect = desk.offsetBy(dx: 0, dy: perched ? 24 : -20)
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
        scene?.drawForeground(in: c)
        c.restoreGState()
    }

    private static func contact(_ point: CGPoint?, right: Bool, aligned: Bool) -> CGPoint {
        if aligned, let point { return point }
        let rest = CGPoint(x: right ? 182 : 133, y: 51)
        let point = point ?? rest
        let blend = max(0, 1 - hypot(point.x - rest.x, point.y - rest.y) / 25)
        return CGPoint(x: point.x + (right ? 13 : 0) * blend, y: point.y + 4 + 11 * blend)
    }

    private static func wrist(in c: CGContext, right: Bool, to point: CGPoint) {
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

    private static func paw(in c: CGContext, right: Bool, at point: CGPoint, grip: CGFloat) {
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
