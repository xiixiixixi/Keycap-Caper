import AppKit
import ImageIO

/// Pelvis, folded hind leg, tail and forepaw painted from Rascal's original coat.
final class RascalAnatomy {
    static let shared: RascalAnatomy? = RascalAnatomy()
    private let pelvis: CGImage
    private let hindLeg: CGImage
    private let tail: CGImage
    let forepaw: CGImage

    private init?() {
        guard let file = Bundle.main.url(forResource: "RascalAnatomy", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil),
              sheet.width == sheet.height, sheet.width.isMultiple(of: 2) else { return nil }
        let half = CGFloat(sheet.width) / 2
        func tile(_ x: CGFloat, _ y: CGFloat) -> CGImage? {
            sheet.cropping(to: CGRect(x: x * half, y: y * half, width: half, height: half))
        }
        guard let pelvis = tile(0,0), let leg = tile(1,0),
              let tail = tile(0,1), let paw = tile(1,1),
              let canvas = Self.canvas(width: 88, height: 152) else { return nil }
        self.pelvis = pelvis
        hindLeg = leg
        self.tail = tail
        // PortraitLimb reads the lower 55% of its template. The toes stay at
        // the contact point and the short cuff overlaps the end of the foreleg.
        canvas.draw(paw, in: CGRect(x: 3, y: 2, width: 82, height: 80))
        guard let template = canvas.makeImage() else { return nil }
        forepaw = template
    }

    private static func canvas(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// The old portrait ended in a horizontal crop behind the keyboard. Blend
    /// just the bottom of its fur into the belly, leaving the face untouched.
    func featherChest(_ image: CGImage) -> CGImage {
        fadePortrait(image, from:0.015, to:0.093)
    }

    func headAndCollar(_ image:CGImage) -> CGImage {
        guard let c = Self.canvas(width:image.width,height:image.height) else { return image }
        let frame = CGRect(x:0,y:0,width:image.width,height:image.height)
        c.draw(image,in:frame)
        // Follow the jawline where the two sides of the old chest meet it.
        // A straight clip through the neck leaves conspicuous coat corners.
        c.translateBy(x:0,y:frame.height)
        c.scaleBy(x:frame.width/768,y:-frame.height/768)
        c.setBlendMode(.destinationOut)
        c.beginPath()
        c.move(to:CGPoint(x:0,y:547))
        c.addQuadCurve(to:CGPoint(x:190,y:493),control:CGPoint(x:143,y:512))
        c.addCurve(to:CGPoint(x:554,y:495),control1:CGPoint(x:291,y:522),control2:CGPoint(x:451,y:527))
        c.addQuadCurve(to:CGPoint(x:768,y:552),control:CGPoint(x:617,y:510))
        c.addLine(to:CGPoint(x:768,y:768)); c.addLine(to:CGPoint(x:0,y:768)); c.closePath()
        c.setFillColor(CGColor(gray:0,alpha:1)); c.fillPath()
        return c.makeImage() ?? image
    }

    private func fadePortrait(_ image:CGImage, from:CGFloat, to:CGFloat) -> CGImage {
        guard let c = Self.canvas(width: image.width, height: image.height),
              let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                                    colors: [CGColor(gray: 1, alpha: 0), CGColor(gray: 1, alpha: 1)] as CFArray,
                                    locations: [0,1]) else { return image }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        c.draw(image, in: bounds)
        c.setBlendMode(.destinationIn)
        c.drawLinearGradient(fade, start: CGPoint(x: 0, y: bounds.height * from),
                             end: CGPoint(x: 0, y: bounds.height * to),
                             options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
        return c.makeImage() ?? image
    }

    func drawTail(in c: CGContext, perched: Bool, standing: CGFloat, phase: CGFloat?,
                  life: CGFloat, gaze: CGVector, effort: CGFloat, tuck: CGFloat) {
        let balance = phase.map { sin(abs($0) - 0.65) } ?? life
        let lift = 0.045 * gaze.dy + 0.09 * effort
        c.saveGState()
        if let phase, phase.sign == .plus {
            c.translateBy(x:316,y:0); c.scaleBy(x:-1,y:1)
        }
        // One attached tail turns with the hip, even halfway through the
        // desk-to-floor transition. Its tip follows the grounded root.
        let fold = min(1,max(0,tuck))
        let root = CGPoint(x:196 + 59*standing - 4.5*fold, y:perched ? 73 : 53 + 78*standing)
        c.translateBy(x:root.x,y:root.y)
        let turn = perched ? -0.13 - 0.055*balance : -0.05 + 0.67*standing + 0.094*balance + lift
        c.rotate(by:turn + (-1.78 - turn)*fold)
        if perched { c.scaleBy(x:1,y:-1) }
        c.concatenate(CGAffineTransform(a:1,b:0,c:0.13*balance,d:1+0.07*balance,tx:0,ty:0))
        c.draw(tail,in:CGRect(x:-6,y:-6,width:83-14*standing,height:49-5*standing))
        c.restoreGState()
    }

    func drawHindquarters(in c: CGContext, deskOpacity: CGFloat) {
        // The outside hind feet stand a little behind the front pair. Knee
        // and ankle stay in one painted piece, rotating about the hip.
        let tucked = deskOpacity
        for side: CGFloat in [-1,1] {
            let x = 158 + side * (44 - 1.8 * tucked)
            let y = 68 + 3.5 * tucked
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: side * 0.025)
            c.scaleBy(x: side, y: 1)
            let foot = -49 + 7 * tucked
            c.draw(hindLeg, in: CGRect(x: -15, y: foot, width: 37, height: 8 - foot))
            c.restoreGState()
        }
        c.draw(pelvis, in: CGRect(x: 98, y: 34 + 3 * tucked, width: 119, height: 53))
    }
}

/// A continuous painted three-quarter body. Vertices near each planted paw
/// follow that foot, fading to zero at its shoulder or hip.
final class RascalStride {
    static let shared = RascalStride()
    private let image: CGImage
    private let bounds = CGRect(x:76, y:10, width:232, height:199)
    private let columns: [CGFloat] = [76,111,128,151,175,191,212,230,251,272,291]
    private let rows: [CGFloat] = [10,24,38,56,76,98,121,148,170]
    private struct Tile {
        let index: Int
        let rect: CGRect
        let textureBounds: CGRect
        let texture: CGImage
    }
    private var grid = [CGPoint]()
    private var tiles = [Tile]()
    private var canvas: CGContext?
    private var lastRaster: CGImage?
    private var lastPoints = [CGPoint]()

    private init?() {
        guard let url = Bundle.main.url(forResource:"RascalAnatomyWalk",withExtension:"png"),
              let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let bitmap = CGImageSourceCreateImageAtIndex(source,0,nil) else { return nil }
        image = bitmap
        let density = CGFloat(bitmap.width)/bounds.width
        for (j,y) in rows.enumerated() {
            for (i,x) in columns.enumerated() {
                let index = grid.count
                grid.append(CGPoint(x:x,y:y))
                guard i+1 < columns.count, j+1 < rows.count else { continue }
                let tile = CGRect(x:x,y:y,width:columns[i+1]-x,height:rows[j+1]-y)
                let pad = tile.insetBy(dx:-1,dy:-1).intersection(bounds)
                let crop = CGRect(x:(pad.minX-bounds.minX)*density,y:(bounds.maxY-pad.maxY)*density,
                                  width:pad.width*density,height:pad.height*density).integral
                if let texture = bitmap.cropping(to:crop) {
                    tiles.append(Tile(index:index,rect:tile,textureBounds:pad,texture:texture))
                }
            }
        }
    }

    private func smooth(_ value:CGFloat,_ low:CGFloat,_ high:CGFloat) -> CGFloat {
        let u = min(1,max(0,(value-low)/(high-low)))
        return u*u*(3-2*u)
    }

    func draw(in c:CGContext, phase:CGFloat?,
              left:CGPoint?, right:CGPoint?, desk:CGFloat) {
        let angle = abs(phase ?? 0)
        let walking = phase != nil
        let footX: [CGFloat] = [115.5,177.0,215,257]
        let floor: [CGFloat] = [20.5,22.5,45,25]
        let hip: [CGFloat] = [98,104,103,125]
        let offsets: [CGFloat] = [0,.pi,0.40 + .pi,0.40]
        var feet = offsets.enumerated().map { n, delta -> CGVector in
            guard walking else { return .zero }
            let p = angle + delta
            return CGVector(dx:(n < 2 ? 8.4:7.2)*sin(p),dy:(n < 2 ? 7.0:5.4)*max(0,-cos(p)))
        }
        for (i,toe) in [left,right].enumerated() {
            guard let toe, !walking else { continue }
            let keyX:CGFloat = i == 0 ? 133 : 182
            let dy = toe.y - (19 + 32*desk)
            let reach = smooth(dy,2,17)
            feet[i] = CGVector(dx:toe.x-keyX + (keyX-footX[i])*reach,
                               dy:dy + (19-floor[i])*reach)
        }
        let sit = walking ? 0 : desk
        let points = grid.map { p -> CGPoint in
            var next = p
            for i in 0..<4 {
                let edge: CGFloat
                switch i {
                case 0: edge = 1 - smooth(p.x,139,155)
                case 1: edge = smooth(p.x,139,155)*(1-smooth(p.x,189,205))
                case 2: edge = smooth(p.x,189,205)*(1-smooth(p.x,226,241))
                default: edge = smooth(p.x,226,241)
                }
                let sway = (1-smooth(p.y,floor[i]+8,hip[i]))*edge
                let bend = sin(.pi*(1-smooth(p.y,floor[i],hip[i]))) * edge
                next.x += feet[i].dx*sway + (i.isMultiple(of:2) ? -1:1)*0.17*feet[i].dy*bend
                next.y += feet[i].dy*sway
            }
            if sit > 0 {
                // Swing the haunches in under the sitting chest. The front
                // feet approach the board as the hip drops behind them.
                let back = smooth(p.x,167,236)
                let front = 1 - back
                let low = 1 - smooth(p.y,30,105)
                next.x += sit * (max(0,146-p.x)*0.49*front - max(0,p.x-163)*0.56)
                next.y += sit * (30*low*front + (10 - 0.57*max(0,p.y-23))*back)
            }
            return next
        }
        c.saveGState()
        defer { c.restoreGState() }
        if let phase, phase.sign == .plus {
            c.translateBy(x:316,y:0); c.scaleBy(x:-1,y:1)
        }
        if walking {
            for i in [0,1,3] {
                let contact = max(0,1-feet[i].dy/7)
                c.setFillColor(CGColor(gray:0.09,alpha:0.025+0.048*contact))
                c.fillEllipse(in:CGRect(x:footX[i]+feet[i].dx-9,y:floor[i]-3,width:18,height:3))
            }
        }
        guard points != grid else { c.draw(image,in:bounds); return }
        if lastPoints != points || lastRaster == nil { rasterize(points) }
        if let lastRaster { c.draw(lastRaster,in:CGRect(origin:.zero,size:CatArt.size)) }
    }

    private func rasterize(_ points:[CGPoint]) {
        let size = CatArt.size
        if canvas == nil {
            canvas = CGContext(data:nil,width:Int(size.width)*2,height:Int(size.height)*2,
                               bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                               bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            canvas?.scaleBy(x:2,y:2)
            canvas?.interpolationQuality = .high
            canvas?.setShouldAntialias(false)
        }
        guard let canvas else { return }
        canvas.clear(CGRect(origin:.zero,size:size))
        let cols = columns.count
        for tile in tiles {
            let i=tile.index, frame=tile.rect
            triangle(CGPoint(x:frame.minX,y:frame.minY),points[i],points[i+1],points[i+cols],
                     width:frame.width,height:frame.height,tile:tile,in:canvas)
            triangle(CGPoint(x:frame.maxX,y:frame.maxY),points[i+cols+1],points[i+cols],points[i+1],
                     width:-frame.width,height:-frame.height,tile:tile,in:canvas)
        }
        lastRaster = canvas.makeImage()
        lastPoints = points
    }

    private func triangle(_ p:CGPoint,_ dest:CGPoint,_ across:CGPoint,_ up:CGPoint,width:CGFloat,
                          height:CGFloat,tile:Tile,in c:CGContext) {
        let a=(across.x-dest.x)/width, b=(across.y-dest.y)/width
        let d=(up.x-dest.x)/height, e=(up.y-dest.y)/height
        guard abs(a*e-b*d)>0.0001 else { return }
        c.saveGState()
        c.beginPath(); c.move(to:dest); c.addLine(to:across); c.addLine(to:up); c.closePath(); c.clip()
        c.concatenate(CGAffineTransform(a:a,b:b,c:d,d:e,tx:dest.x-a*p.x-d*p.y,ty:dest.y-b*p.x-e*p.y))
        c.draw(tile.texture,in:tile.textureBounds)
        c.restoreGState()
    }
}
