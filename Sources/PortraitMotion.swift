import AppKit

/// Feet stay on the desk, the chest can bear weight, and the skull moves as a
/// single piece above the neck. Eyes, shoulders and fur use the same map.
struct PortraitMotion {
    let neck: CGFloat
    let head: CGAffineTransform
    private let chestX: CGFloat
    private let chestY: CGFloat
    private let expansion: CGFloat

    init(neck: CGFloat, reach: CGFloat = 0, scene: DeskScene.Frame? = nil,
         affection: PetAffectionPose = .neutral, life: CGFloat = 0, weight: CGFloat = 0,
         tempo: TypingTempo.Pose = .init(), pantingCat: Bool = false) {
        self.neck = neck
        // A rush braces the shoulders and drives the head down on contact.
        // Rascal catches her breath through the jaw and front legs alone.
        let droop = pantingCat ? 0 : tempo.rest
        let sigh = pantingCat ? 0 : tempo.exhale
        let lean = (scene?.lean ?? 0) - 15 * reach + 3.1 * tempo.lean - 3.5 * droop
        let lift = (scene?.bodyLift ?? 0) - 6.8 * tempo.urgency - 3.0 * tempo.impact - 8.8 * droop - 1.8 * sigh
        let tilt = affection.tilt + (scene?.headTilt ?? 0) + 0.043 * reach - 0.013 * weight
            - 0.043 * tempo.lean + 0.115 * droop
        let pivot = CGPoint(x: 160, y: neck - 13)
        head = CGAffineTransform(translationX: pivot.x + lean + 0.9 * weight - affection.tilt * 21,
                                 y: pivot.y + lift + affection.lift * 0.74 + 0.48 * life - abs(weight) * 0.8)
            .rotated(by: tilt)
            .translatedBy(x: -pivot.x, y: -pivot.y)
        chestX = 0.33 * lean + 1.45 * weight
        chestY = 0.26 * lift - 0.72 * abs(weight) + life * 0.38 + 4.9 * tempo.urgency - 1.8 * sigh
        expansion = life * 0.008 + 0.035 * tempo.urgency - 0.024 * sigh
    }

    static func neck(for character: PetCharacter) -> CGFloat {
        switch character {
        case .cat: return 98
        case .rascal: return 107
        case .dog: return 97
        case .rabbit: return 99
        case .giraffe: return 159
        case .raccoon: return 112
        case .redPanda: return 109
        case .otter: return 122
        }
    }

    static let base: CGFloat = 55

    func map(_ p: CGPoint) -> CGPoint {
        if p.y >= neck { return p.applying(head) }
        guard p.y > Self.base else { return p }
        let t = (p.y - Self.base) / (neck - Self.base)
        let w = t * t * (3 - 2 * t)
        let middle = 4 * t * (1 - t)
        let q = p.applying(head)
        return CGPoint(x: p.x + (q.x - p.x) * w + (chestX + expansion * (p.x - 160)) * middle,
                       y: p.y + (q.y - p.y) * w + chestY * middle)
    }

    var atRest: Bool { head.isIdentity && chestX == 0 && chestY == 0 && expansion == 0 }
}

/// Only the neck and chest are skinned. Quartz's window compositor can
/// antialias adjoining clips independently. Assemble the mesh at display
/// resolution in one bitmap so the window composites the silhouette once.
final class PortraitSkin {
    private struct Strip {
        let lower: CGFloat
        let upper: CGFloat
        let texture: CGImage
        let bounds: CGRect
    }

    private let original: CGImage
    private let frame: CGRect
    private let strips: [Strip]
    private var surface: CGContext?

    init(image: CGImage, frame: CGRect, neck: CGFloat) {
        original = image
        self.frame = frame
        let px = CGFloat(image.height) / frame.height
        let cuts = [frame.minY, PortraitMotion.base] + (1...5).map {
            PortraitMotion.base + (neck - PortraitMotion.base) * CGFloat($0) / 5
        } + [frame.maxY]
        strips = zip(cuts, cuts.dropFirst()).compactMap { lower, upper in
            let start = max(0, floor((frame.maxY - upper) * px) - 2)
            let end = min(CGFloat(image.height), ceil((frame.maxY - lower) * px) + 2)
            guard let crop = image.cropping(to: CGRect(x: 0, y: start, width: CGFloat(image.width), height: end - start)) else { return nil }
            let box = CGRect(x: frame.minX, y: frame.maxY - end / px, width: frame.width, height: (end - start) / px)
            return Strip(lower: lower, upper: upper, texture: crop, bounds: box)
        }
    }

    func draw(in c: CGContext, motion: PortraitMotion) {
        guard !motion.atRest else { c.draw(original, in: frame); return }
        let bounds = CGRect(origin: .zero, size: CatArt.size)
        // A window may record with an identity CTM and replay at Retina scale.
        let xUnit = c.convertToDeviceSpace(CGSize(width: 1, height: 0))
        let yUnit = c.convertToDeviceSpace(CGSize(width: 0, height: 1))
        let density = max(hypot(xUnit.width, xUnit.height), hypot(yUnit.width, yUnit.height))
        let scale = min(3, max(1, ceil(density)))
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        if surface?.width != width || surface?.height != height {
            surface = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            surface?.setAllowsAntialiasing(false)
            surface?.interpolationQuality = .high
            surface?.scaleBy(x: scale, y: scale)
        }
        if let surface {
            surface.clear(bounds)
            drawStrips(in: surface, motion: motion)
            if let body = surface.makeImage() {
                c.draw(body, in: bounds)
                return
            }
        }
        // Preserve the face's registration even if the backing store is unavailable.
        c.saveGState()
        c.concatenate(motion.head)
        c.draw(original, in: frame)
        c.restoreGState()
    }

    private func drawStrips(in c: CGContext, motion: PortraitMotion) {
        for strip in strips {
            if strip.lower >= motion.neck || strip.upper <= PortraitMotion.base {
                c.saveGState()
                if strip.lower >= motion.neck { c.concatenate(motion.head) }
                c.setShouldAntialias(false)
                c.clip(to: CGRect(x: frame.minX, y: strip.lower, width: frame.width, height: strip.upper - strip.lower))
                c.draw(strip.texture, in: strip.bounds)
                c.restoreGState()
                continue
            }
            let bl = CGPoint(x: frame.minX, y: strip.lower)
            let br = CGPoint(x: frame.maxX, y: strip.lower)
            let tl = CGPoint(x: frame.minX, y: strip.upper)
            let tr = CGPoint(x: frame.maxX, y: strip.upper)
            let a = motion.map(bl), b = motion.map(br), d = motion.map(tl), e = motion.map(tr)
            let h = strip.upper - strip.lower
            drawTriangle(origin: bl, out: a, across: b, beside: d, width: frame.width, height: h, strip: strip, in: c)
            drawTriangle(origin: tr, out: e, across: d, beside: b, width: -frame.width, height: -h, strip: strip, in: c)
        }
    }

    private func drawTriangle(origin p: CGPoint, out q: CGPoint, across u: CGPoint, beside v: CGPoint,
                              width: CGFloat, height: CGFloat, strip: Strip, in c: CGContext) {
        let a = (u.x - q.x) / width, b = (u.y - q.y) / width
        let d = (v.x - q.x) / height, e = (v.y - q.y) / height
        let t = CGAffineTransform(a: a, b: b, c: d, d: e, tx: q.x - a * p.x - d * p.y, ty: q.y - b * p.x - e * p.y)
        c.saveGState()
        c.setShouldAntialias(false)
        c.beginPath(); c.move(to: q); c.addLine(to: u); c.addLine(to: v); c.closePath(); c.clip()
        c.concatenate(t)
        c.draw(strip.texture, in: strip.bounds)
        c.restoreGState()
    }
}

/// The palm keeps its original length while two short segments change angle at
/// the elbow. Both joints use fur sampled from the actual animal portrait.
final class PortraitLimb {
    enum Layer { case complete, arm, fingers }

    private let fur: CGImage
    private let palm: CGImage
    private let gripWrist: CGVector?
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    init?(fur: CGImage, straightPaw: CGImage, gripWrist: CGVector? = nil) {
        self.fur = fur
        self.gripWrist = gripWrist
        let w = straightPaw.width, h = Int(Double(straightPaw.height) * 0.55)
        guard let tip = straightPaw.cropping(to: CGRect(x: 0, y: straightPaw.height - h, width: w, height: h)),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: Self.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let area = CGRect(x: 0, y: 0, width: w, height: h)
        c.draw(tip, in: area)
        if let fade = CGGradient(colorsSpace: Self.space, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 1]) {
            c.setBlendMode(.destinationIn)
            c.drawLinearGradient(fade, start: CGPoint(x: 0, y: CGFloat(h) * 0.70), end: CGPoint(x: 0, y: h),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        guard let palm = c.makeImage() else { return nil }
        self.palm = palm
    }

    func draw(in c: CGContext, shoulder: CGPoint, toe: CGPoint, side: CGFloat, grip: CGFloat, gripImage: CGImage?, hoof: Bool, layer: Layer = .complete) {
        let dx = toe.x - shoulder.x, dy = toe.y - shoulder.y
        let distance = max(1, hypot(dx, dy))
        let custom = gripImage != nil ? grip : 0
        let sideBend = min(17, max(5, 24 - 0.31 * distance))
        let bend = gripWrist == nil ? sideBend : sideBend * (1 - 0.78 * custom)
        let elbow = CGPoint(x: shoulder.x + dx * 0.45 + side * bend,
                            y: shoulder.y + dy * 0.40 + max(0, -dy - 34) * 0.10)
        let distalDistance = max(1, hypot(elbow.x - toe.x, elbow.y - toe.y))
        let ux = (elbow.x - toe.x) / distalDistance, uy = (elbow.y - toe.y) / distalDistance
        let armAngle = atan2(-ux, uy)
        let openAngle = min(1.16, max(-1.16, armAngle))
        var palmAngle = openAngle * (1 - grip * 0.72)
        var joint = CGVector(dx: 0, dy: 12.5)
        if let gripWrist, custom > 0 {
            // A sideways pinch pivots about the fingers while the fur at the
            // top of this painted paw stays directly on the forearm.
            let aligned = min(2.2, max(-2.2, armAngle + atan2(gripWrist.dx, gripWrist.dy)))
            palmAngle = openAngle + (aligned - openAngle) * custom
            joint.dx = gripWrist.dx * custom
            joint.dy += (gripWrist.dy - joint.dy) * custom
        }
        let wrist = CGPoint(x: toe.x + joint.dx * cos(palmAngle) - joint.dy * sin(palmAngle),
                            y: toe.y + joint.dx * sin(palmAngle) + joint.dy * cos(palmAngle))
        if layer != .fingers {
            paintArm(in: c, from: shoulder, elbow: elbow, to: wrist, fittedCuff: gripWrist == nil ? 0 : custom)
        }
        if layer == .arm { return }
        c.saveGState()
        c.translateBy(x: toe.x, y: toe.y); c.rotate(by: palmAngle)
        let w: CGFloat = hoof ? 16.0 : 20.0
        let palmFrame = CGRect(x: -w / 2, y: -1.5, width: w, height: hoof ? 19 : 21)
        let gripW: CGFloat = 22.5
        let gripH = gripImage.map { min(29, gripW * CGFloat($0.height) / CGFloat($0.width)) } ?? 0
        // As the fingers open, bring the long curled tips back to the straight
        // paw's toe. Both silhouettes must meet at the partial reveal edge.
        let curl = layer == .fingers ? custom : 1
        let gripFrame = CGRect(x: -gripW * (0.35 - 0.06 * curl),
                               y: -1.2 + (1.2 - gripH * 0.32) * curl,
                               width: gripW * (0.7 + 0.3 * curl), height: gripH * (0.70 + 0.30 * curl))
        let blending = custom > 0 && custom < 1
        if blending, gripWrist != nil, let gripImage {
            // The pinching fingers stick out beyond the straight paw. Reveal them
            // from fingertip to wrist with an opaque edge, keeping one silhouette.
            let area = palmFrame.union(gripFrame).insetBy(dx: -1, dy: -1)
            let split = area.minY + area.height * custom
            c.saveGState()
            c.clip(to: CGRect(x: area.minX, y: split, width: area.width, height: area.maxY - split))
            c.draw(palm, in: palmFrame)
            c.restoreGState()
            c.clip(to: CGRect(x: area.minX, y: area.minY, width: area.width, height: split - area.minY))
            c.draw(gripImage, in: gripFrame)
            c.restoreGState()
            return
        }
        // Weight both opaque coats inside their own layer so key legends cannot
        // show through the palm while the fingers close around an object.
        if blending { c.beginTransparencyLayer(auxiliaryInfo: nil) }
        if custom < 1 {
            c.setAlpha(1 - custom)
            c.draw(palm, in: palmFrame)
        }
        if let gripImage, custom > 0 {
            if blending { c.setBlendMode(.plusLighter) }
            c.setAlpha(custom)
            c.draw(gripImage, in: gripFrame)
        }
        if blending { c.endTransparencyLayer() }
        c.restoreGState()
    }

    private func paintArm(in c: CGContext, from shoulder: CGPoint, elbow: CGPoint, to wrist: CGPoint, fittedCuff: CGFloat) {
        let dx = shoulder.x - wrist.x, dy = shoulder.y - wrist.y
        let len = max(1, hypot(dx, dy))
        let angle = atan2(-dx, dy)
        c.saveGState()
        c.translateBy(x: wrist.x, y: wrist.y)
        c.rotate(by: angle)
        // Convert the elbow to this wrist-to-shoulder coordinate system.
        let ex = (elbow.x - wrist.x) * cos(angle) + (elbow.y - wrist.y) * sin(angle)
        let ey = -(elbow.x - wrist.x) * sin(angle) + (elbow.y - wrist.y) * cos(angle)
        let bend = max(-13, min(13, ex)), middle = max(4, min(len - 1, ey))
        let halfWidth = 6.5 - 2.8 * fittedCuff
        let cuffY = -5 + 5.5 * fittedCuff
        let contour = CGMutablePath()
        contour.move(to: CGPoint(x: -halfWidth, y: cuffY))
        contour.addQuadCurve(to: CGPoint(x: -9.8, y: len + 3), control: CGPoint(x: bend * 1.65 - 9.3, y: middle))
        contour.addQuadCurve(to: CGPoint(x: 9.8, y: len + 3), control: CGPoint(x: 0, y: len + 10))
        contour.addQuadCurve(to: CGPoint(x: halfWidth, y: cuffY), control: CGPoint(x: bend * 1.65 + 9.3, y: middle))
        contour.addQuadCurve(to: CGPoint(x: -halfWidth, y: cuffY), control: CGPoint(x: 0, y: cuffY - 4 * fittedCuff))
        contour.closeSubpath()
        c.addPath(contour)
        c.clip()
        let ext = max(12, abs(bend) + 12)
        let box = CGRect(x: -ext, y: -5, width: ext * 2, height: len + 15)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.draw(fur, in: box)
        let shade = CGColor(srgbRed: 0.13, green: 0.09, blue: 0.08, alpha: 0.26)
        let clear = CGColor(gray: 0, alpha: 0)
        if let g = CGGradient(colorsSpace: Self.space, colors: [shade, clear, clear, shade] as CFArray, locations: [0, 0.27, 0.7, 1]) {
            c.drawLinearGradient(g, start: CGPoint(x: -ext, y: 0), end: CGPoint(x: ext, y: 0), options: [])
        }
        if let fade = CGGradient(colorsSpace: Self.space, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 1]) {
            c.setBlendMode(.destinationIn)
            c.drawLinearGradient(fade, start: CGPoint(x: 0, y: max(4, len - 8)), end: CGPoint(x: 0, y: len + 7),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        c.endTransparencyLayer()
        c.restoreGState()
    }
}
