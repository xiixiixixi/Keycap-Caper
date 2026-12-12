import AppKit

/// Window and walking poses use the full-size desktop portrait. Only a window
/// edge can occlude its base. Story props keep their usual screen coordinates.
struct RascalTravelPose {
    static let ledge: CGFloat = 60
    let body: CGAffineTransform
    let left: CGPoint
    let right: CGPoint
    let perched: Bool

    init(perched: Bool, phase: CGFloat?, scroll: CGFloat = 0) {
        self.perched = perched
        if perched {
            let turn = min(1, max(-1, scroll))
            body = CGAffineTransform(translationX: 158 + 0.7 * turn, y: 103 - turn)
                .rotated(by: 0.022 - 0.012 * turn).translatedBy(x: -158, y: -107)
            left = CGPoint(x: 132, y: 53)
            right = CGPoint(x: 181 + 2.4 * turn, y: 53 + 2.5 * abs(turn))
        } else {
            let stride = sin(phase ?? 0)
            body = CGAffineTransform(translationX: 1.2 * stride, y: 1.3 * stride * stride)
            left = CGPoint(x: 138 + 6.0 * stride, y: 18 + 6.5 * max(0, cos(phase ?? 0)))
            right = CGPoint(x: 176 - 6.0 * stride, y: 18 + 6.5 * max(0, -cos(phase ?? 0)))
        }
    }

    func drawShadow(in c: CGContext) {
        c.saveGState()
        defer { c.restoreGState() }
        let base = perched ? CGRect(x: 112, y: Self.ledge - 1.7, width: 94, height: 3.3)
                           : CGRect(x: 103, y: 17, width: 109, height: 4)
        for i in 0..<3 {
            c.setFillColor(CGColor(gray: 0.12, alpha: 0.035))
            c.fillEllipse(in: base.insetBy(dx: CGFloat(i) * 5, dy: CGFloat(i) * 0.42))
        }
    }
}

/// Parts only the original smile seam. The corners, nose, whiskers, fang and
/// body stay in the portrait. The moving lower lip is sampled from its own fur.
struct RascalJaw {
    private let levels: [CGImage]
    private let target: CGRect

    init?(image: CGImage, frame: CGRect) {
        let scale = CGFloat(image.width) / frame.width
        let source = CGRect(x: (139 - frame.minX) * scale, y: (frame.maxY - 140) * scale,
                            width: 36 * scale, height: 22 * scale).integral
        guard let crop = image.cropping(to: source) else { return nil }
        let w = crop.width, h = crop.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let format = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        guard let pixels = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: colorSpace, bitmapInfo: format.rawValue),
              let buffer = pixels.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        pixels.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        let sourcePixels = Array(UnsafeBufferPointer(start: buffer, count: w*h*4))
        target = CGRect(x: frame.minX + source.minX / scale, y: frame.maxY - source.maxY / scale,
                        width: CGFloat(w) / scale, height: CGFloat(h) / scale)

        // Measured along the seam on the 2.6 portrait. Stop before the little
        // ivory tooth, where the right side of the grin turns upwards.
        let seam: [(x: CGFloat, y: CGFloat)] = [(141,137.3),(145,134.7),(149,133.25),(153,132.8),
                                                  (155,133.25),(157,134.2),(158,133.75),(160,132.55),
                                                  (164,131.85),(167,132.08),(170,133.02),(173,134.45)]
        var images: [CGImage] = []
        for level in 1...14 {
            var out = [UInt8](repeating: 0, count: w*h*4)
            for x in 0..<w {
                let worldX = target.minX + (CGFloat(x) + 0.5) / scale
                guard let j = seam.dropFirst().firstIndex(where: { $0.x >= worldX }),
                      worldX >= seam[0].x else { continue }
                let a = seam[j-1], b = seam[j]
                let worldY = a.y + (b.y-a.y) * (worldX-a.x) / (b.x-a.x)
                let lipRow = (target.maxY-worldY)*scale - 0.5
                let u = (worldX-141)/32
                let opening = pow(max(0, sin(.pi*u)), 1.6) * (3.7*scale*CGFloat(level)/14)
                guard opening > 0.025 else { continue }
                for y in 0..<h {
                    let below = CGFloat(y) - lipRow
                    guard below >= 0, below < 13*scale else { continue }
                    // Hold the dark fibers of the actual seam between the lips.
                    // Under it, let the original lower jaw slide down into the chin.
                    let follow = min(1, max(0, (13*scale-below)/(13*scale-opening)))
                    let sy = below <= opening ? lipRow : CGFloat(y) - opening*follow*follow
                    let lo = max(0,min(h-1,Int(floor(sy)))), hi = min(h-1,lo+1)
                    let blend = max(0,min(1,sy-CGFloat(lo)))
                    let dest = (y*w+x)*4, first = (lo*w+x)*4, next = (hi*w+x)*4
                    for channel in 0..<3 {
                        out[dest+channel] = UInt8(clamping: Int((CGFloat(sourcePixels[first+channel])*(1-blend)
                                                              + CGFloat(sourcePixels[next+channel])*blend).rounded()))
                    }
                    out[dest+3] = 255
                }
            }
            guard let provider = CGDataProvider(data: Data(out) as CFData),
                  let result = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                                      bytesPerRow: w*4, space: colorSpace, bitmapInfo: format,
                                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { return nil }
            images.append(result)
        }
        levels = images
    }

    func draw(in c: CGContext, amount: CGFloat) {
        let n = min(levels.count, Int((max(0, amount)*CGFloat(levels.count)).rounded()))
        if n > 0 { c.draw(levels[n-1], in: target) }
    }
}
