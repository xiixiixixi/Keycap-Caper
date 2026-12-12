import AppKit

/// The walking cat and moving tail can uncover the window below them. Sample
/// the same artwork at the pointer, including the open space above the carton.
final class PetPixelProbe {
    private let pixel = CGRect(x: 0, y: 0, width: 1, height: 1)
    private let canvas: CGContext
    private let graphics: NSGraphicsContext
    private let rgba: UnsafeMutablePointer<UInt8>

    init?() {
        guard let canvas = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                 CGBitmapInfo.byteOrder32Big.rawValue),
              let data = canvas.data else { return nil }
        self.canvas = canvas
        graphics = NSGraphicsContext(cgContext: canvas, flipped: false)
        rgba = data.assumingMemoryBound(to: UInt8.self)
    }

    func contains(_ point: CGPoint, scale: CGFloat = 1, draw: (CGContext) -> Void) -> Bool {
        canvas.clear(pixel)
        canvas.saveGState()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        canvas.scaleBy(x: scale, y: scale)
        canvas.translateBy(x: -floor(point.x * scale) / scale, y: -floor(point.y * scale) / scale)
        draw(canvas)
        NSGraphicsContext.restoreGraphicsState()
        canvas.restoreGState()
        canvas.flush()
        return rgba[3] > 96
    }
}

/// Sample the illustrated silhouette once for each stance. Empty pixels in the
/// floating panel let clicks through to the page or window underneath.
struct PetHitMask {
    let character: PetCharacter
    let perched: Bool
    let walking: Bool
    private let coverage: [UInt8]
    private let width = Int(CatArt.size.width)
    private let height = Int(CatArt.size.height)

    init?(character: PetCharacter, perched: Bool, walking: Bool) {
        self.character = character
        self.perched = perched
        self.walking = walking
        guard let canvas = CGContext(data: nil, width: width, height: height,
                                     bitsPerComponent: 8, bytesPerRow: width * 4,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                 CGBitmapInfo.byteOrder32Big.rawValue),
              let pixels = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
        CatArt.draw(in: canvas, gaze: .zero, blink: 0, leftPress: 0, rightPress: 0,
                    keyIndex: nil, character: character, perched: perched, walkPhase: walking ? 0 : nil)
        NSGraphicsContext.restoreGraphicsState()
        canvas.flush()
        coverage = stride(from: 3, to: width * height * 4, by: 4).map { pixels[$0] }
    }

    func contains(_ point: CGPoint) -> Bool {
        guard point.x >= 0, point.y >= 0, point.x < CGFloat(width), point.y < CGFloat(height) else { return false }
        let row = height - 1 - Int(point.y)
        return coverage[row * width + Int(point.x)] > 96
    }
}
