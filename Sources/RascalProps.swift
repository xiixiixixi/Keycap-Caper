import AppKit
import ImageIO

/// Miniatures use the same warm ink, paper and enamel palette at actual desk scale.
enum RascalProps {
    private static let ink = 0x423C35, paper = 0xFFF4D9, cream = 0xE7D0A9
    private static let teal = 0x508B83, navy = 0x365A62, orange = 0xDB8050
    private static let gold = 0xE2AF5B, paleGold = 0xFFE7A2
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func color(_ rgb: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,
                blue:CGFloat(rgb&255)/255,alpha:a)
    }

    private struct Brush {
        let c: CGContext
        func path(_ fill: Int?, _ edge: Int? = nil, width: CGFloat = 0.85, _ make: (CGMutablePath)->Void) {
            let p = CGMutablePath()
            make(p)
            if let fill { c.setFillColor(color(fill)); c.addPath(p); c.fillPath() }
            if let edge { c.setStrokeColor(color(edge)); c.setLineWidth(width); c.addPath(p); c.strokePath() }
        }
        func poly(_ points: [CGPoint], _ fill: Int, _ edge: Int? = nil) {
            guard let first = points.first else { return }
            path(fill,edge) { p in
                p.move(to:first); for q in points.dropFirst() { p.addLine(to:q) }; p.closeSubpath()
            }
        }
        func line(_ x: CGFloat,_ y: CGFloat,_ u: CGFloat,_ v: CGFloat,_ col: Int,_ w: CGFloat = 1) {
            path(nil,col,width:w) { p in p.move(to:pt(x,y));p.addLine(to:pt(u,v)) }
        }
        func curve(_ a: CGPoint,_ b: CGPoint,_ end: CGPoint,_ col: Int,_ w: CGFloat = 1) {
            path(nil,col,width:w) { p in p.move(to:a);p.addQuadCurve(to:end,control:b) }
        }
        func ellipse(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ col: Int,_ edge: Int? = nil) {
            path(col,edge) { p in p.addEllipse(in:CGRect(x:x,y:y,width:w,height:h)) }
        }
        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ col:Int,_ edge:Int?=nil) {
            path(col,edge) { p in p.addRoundedRect(in:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r) }
        }
        func enamel(_ top:Int,_ bottom:Int,_ edge:Int, shape:CGPath) {
            let rect=shape.boundingBoxOfPath
            c.saveGState()
            c.addPath(shape); c.clip()
            if let gradient=CGGradient(colorsSpace:space,colors:[color(top),color(bottom)] as CFArray,locations:nil) {
                c.drawLinearGradient(gradient,start:pt(rect.midX,rect.maxY),end:pt(rect.midX,rect.minY),options:[])
            }
            c.restoreGState()
            c.addPath(shape); c.setStrokeColor(color(edge)); c.setLineWidth(0.9); c.strokePath()
        }
        func local(_ x:CGFloat,_ y:CGFloat,_ angle:CGFloat=0,_ body:()->Void) {
            c.saveGState(); c.translateBy(x:x,y:y); c.rotate(by:angle); body(); c.restoreGState()
        }
        func pawPrint(_ x:CGFloat,_ y:CGFloat,_ scale:CGFloat,_ tint:Int) {
            local(x,y,-0.16) {
                c.scaleBy(x:scale,y:scale)
                ellipse(-2.6,-2.8,5.2,4,tint)
                for (a,b) in [(-3.0,0.3),(-1.3,2.4),(1.0,2.5),(2.9,0.7)] {
                    ellipse(a-0.8,b-1,1.6,2.2,tint)
                }
            }
        }
    }

    private static func pt(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:x,y:y) }
    private static func phase(_ t:CGFloat,_ a:CGFloat,_ b:CGFloat)->CGFloat { RascalVignette.ramp(t,a,b) }

    // On the sill the handle pivots in the extended paw. The prints follow the
    // arc of the lens so each one is actually visible through the glass.
    static func windowLens(at scan: CGFloat) -> CGPoint {
        pt(186 - 28*cos(0.9*scan),PetShelf.pawLine - 18 - 28*sin(0.9*scan))
    }

    private static func trailMark(_ index: Int, _ pose: RascalVignette.Pose) -> CGPoint {
        if pose.origin.y < PetShelf.pawLine { return windowLens(at: CGFloat(index)/3) }
        return pt(161+CGFloat(index)*14,70+CGFloat(index%2)*5)
    }

    static func draw(_ pose:RascalVignette.Pose, foreground:Bool, in c:CGContext) {
        guard pose.alpha>0, !foreground, pose.kind != .box else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineCap(.round); c.setLineJoin(.round)
        c.setAlpha(pose.alpha); c.beginTransparencyLayer(auxiliaryInfo:nil)
        let brush = Brush(c:c)
        if !foreground {
            switch pose.kind {
            case .stamp: stampPaper(brush,printed:pose.phase>0.49)
            case .tea:
                // Friction carries the saucer with the upright cup.
                brush.ellipse(pose.origin.x-21,51,43,8,0x54877D,navy)
                brush.ellipse(pose.origin.x-18,54,36,4,0xA3C1AC,navy)
            case .magnifier:
                for i in 0..<4 {
                    let mark = trailMark(i, pose)
                    brush.pawPrint(mark.x,mark.y,0.75,0xAE8B67)
                }
            default: break
            }
        }
        c.translateBy(x:pose.origin.x,y:pose.origin.y); c.rotate(by:pose.rotation)
        switch pose.kind {
        case .paperPlane: plane(brush)
        case .tea: tea(brush,pose.phase)
        case .sardines: sardines(brush,pose.action)
        case .hourglass: hourglass(brush,pose.phase)
        case .paperBoat: boat(brush,pose.action)
        case .pencil: pencil(brush,pose.action)
        case .bell: bell(brush,pose.action,pose.phase)
        case .box: break
        case .gum: gum(brush,pose.action,pose.phase)
        case .stamp: stamp(brush)
        case .bookmark: bookmark(brush,pose.action)
        case .pageTurn: book(brush,pose.action)
        case .magnifier: magnifier(brush,pose)
        case .firefly: firefly(brush,pose.phase)
        }
        c.endTransparencyLayer()
    }

    private static func plane(_ b:Brush) {
        b.poly([pt(-22,9), pt(25,3),pt(-11,-12),pt(-12,-4)],paper,navy)
        b.poly([pt(-12,-4),pt(25,3),pt(-11,-12)],0x9EBEBA,navy)
        b.poly([pt(-21,-3),pt(25,3),pt(-22,9),pt(-7,2)],0xF9EBD0,navy)
        b.line(-14,6,7,3,0xDD936B,1.6)
    }

    private static func tea(_ b:Brush,_ t:CGFloat) {
        b.ellipse(7,-4,17,17,teal,navy); b.ellipse(12,0,8,9,cream,navy)
        let cup=CGMutablePath()
        cup.move(to:pt(-16,9));cup.addLine(to:pt(13,9));cup.addQuadCurve(to:pt(7,-10),control:pt(13,-9))
        cup.addQuadCurve(to:pt(-10,-10),control:pt(0,-12));cup.addQuadCurve(to:pt(-16,9),control:pt(-15,-6));cup.closeSubpath()
        b.enamel(0x80BEB1,0x3E7976,navy,shape:cup)
        b.ellipse(-16,6,29,7,paper,navy); b.ellipse(-13,7,23,4,0xA56B42)
        b.ellipse(-9,8,9,2,0xE9C49B)
        b.pawPrint(-2,-2,0.95,0xEAD9AE)
        for i in 0...1 {
            let drift=CGFloat(i)*7+1.7*sin(t*18+CGFloat(i)), h=16+2*sin(t*14+CGFloat(i)*2)
            b.curve(pt(-6+drift,13),pt(-10+drift,h+1),pt(-5+drift,h+4),0xD6C8AF,0.95)
        }
    }

    private static func sardines(_ b:Brush,_ a:CGFloat) {
        b.box(-20,-8,40,17,6,0x679D89,navy)
        b.box(-19,-5,38,6,1.8,0xE2B05F)
        b.ellipse(-20,4,40,12,0xD8DEBC,navy)
        b.ellipse(-16,6.8,32,7,0x626B57)
        let lid=CGMutablePath()
        lid.move(to:pt(-18,9));lid.addQuadCurve(to:pt(18-32*a,10+17*a),control:pt(-3,5+5*a))
        lid.addQuadCurve(to:pt(-17,12),control:pt(16-34*a,18+18*a));lid.closeSubpath()
        b.enamel(0xF7E7AE,0xA9B7A4,navy,shape:lid)
        b.ellipse(5-26*a,10+16*a,8,4,cream,navy)
        if a>0.08 {
            b.c.saveGState(); b.c.clip(to:CGRect(x:-16+32*(1-a),y:5,width:32*a,height:8))
            b.poly([pt(3,10),pt(-3,13),pt(-3,7)],0xE5C4A6)
            b.ellipse(1,8,12,5,0xB7C9BB); b.ellipse(9,10,1.4,1.4,ink)
            b.c.restoreGState()
        }
    }

    private static func hourglass(_ b:Brush,_ t:CGFloat) {
        let glass=CGMutablePath()
        glass.move(to:pt(-11,17));glass.addLine(to:pt(11,17));glass.addQuadCurve(to:pt(2,0),control:pt(10,7))
        glass.addQuadCurve(to:pt(11,-17),control:pt(10,-8));glass.addLine(to:pt(-11,-17))
        glass.addQuadCurve(to:pt(-2,0),control:pt(-10,-7));glass.addQuadCurve(to:pt(-11,17),control:pt(-10,8));glass.closeSubpath()
        b.path(0xC4DED4,navy) { $0.addPath(glass) }
        b.c.saveGState();b.c.addPath(glass);b.c.clip()
        let fill=phase(t,0.43,0.94)
        // The old lower chamber becomes the upper one after the flip.
        b.poly([pt(-13,-17),pt(13,-17),pt(13,-6-10*fill),pt(-13,-6-10*fill)],gold)
        let pile=15-10*fill
        b.poly([pt(-10,18),pt(10,18),pt(7,16),pt(1,pile),pt(-7,16)],0xD79443)
        if t>0.43 && t<0.94 {
            b.line(0,-3,0,pile,0xD99B43,0.8)
            b.ellipse(-0.8,1+5*sin(t*40),1.6,2.4,0xC98031)
        }
        b.curve(pt(-7,14),pt(-7,9),pt(-4,6),0xF7F0D8,1.3)
        b.c.restoreGState()
        for y in [-19.0,16.0] { b.box(-14,y,28,4,1.4,0x9C6740,ink);b.line(-10,y+2.9,10,y+2.9,gold,0.8) }
        b.line(-13,-16,-13,16,navy,1.2); b.line(13,-16,13,16,navy,1.2)
    }

    private static func boat(_ b:Brush,_ a:CGFloat) {
        let sail=phase(a,0.15,0.87), bow=phase(a,0.32,1)
        let flatten=1-phase(a,0.02,0.35)
        if flatten>0 {
            b.poly([pt(-24,-2),pt(-17,9+6*flatten),pt(14,9+7*flatten),pt(24,-2)],paper,navy)
            b.line(-17,8+6*flatten,3,2,cream,0.9)
            b.line(3,2,14,8+7*flatten,cream,0.9)
        }
        b.poly([pt(-25,-3),pt(-12,7+2*bow),pt(18,8),pt(25,-1)],0xC3D8CD,navy)
        b.poly([pt(-17,-1),pt(2,5+17*sail),pt(15,0)],paper,navy)
        b.poly([pt(2,5+17*sail),pt(9,1),pt(15,0)],cream)
        b.poly([pt(-26,2+3*bow),pt(-15,-3-5*bow),pt(13,-4-4*bow),pt(26,4+3*bow),pt(2,0)],0xE8B584,ink)
        b.line(-16,-3-4*bow,10,-4-3*bow,0xB07951,0.8)
    }

    private static func pencil(_ b:Brush,_ a:CGFloat) {
        b.poly([pt(-22,-3),pt(17,-3),pt(17,3),pt(-22,3)],0xD99045,ink)
        let ridge=sin(a*5 * .pi)
        b.line(-20,0.9+ridge,15,0.9+ridge,0xFFCE71,1.5)
        b.poly([pt(-22,3),pt(-31,0),pt(-22,-3)],cream,ink)
        b.poly([pt(-28,1.2),pt(-31,0),pt(-28,-1.2)],ink)
        b.box(16,-3,5,6,0.7,0x9CADA2,ink);b.box(21,-3,7,6,1.6,0xD98477,ink)
        b.line(18,-2,18,2,paper,0.7)
    }

    private static func bell(_ b:Brush,_ hit:CGFloat,_ t:CGFloat) {
        b.box(-20,-4,40,6,2.6,0x43544D,ink);b.box(-17,0,34,3,1.2,0xAD8651,ink)
        let dome=CGMutablePath()
        dome.move(to:pt(-16,3));dome.addQuadCurve(to:pt(0,16),control:pt(-14,15.5))
        dome.addQuadCurve(to:pt(16,3),control:pt(14,16));dome.closeSubpath()
        b.enamel(paleGold,0xB7843E,ink,shape:dome)
        b.curve(pt(-11,7),pt(-10,11),pt(-6,12),paper,1.35)
        b.box(-1.5,15,3,5-3.5*hit,0.5,navy)
        b.ellipse(-4,17.5-3.5*hit,8,3.8,gold,ink)
        for ping in [0.25,0.52] {
            let wave=(t-ping)/0.14
            if wave>0 && wave<1 {
                b.c.saveGState(); b.c.setAlpha(1-wave)
                for s in [-1.0,1.0] {
                    b.curve(pt(s*(18+4*wave),14),pt(s*(22+4*wave),11),pt(s*(22+4*wave),7),0xB98743,1.4)
                }
                b.c.restoreGState()
            }
        }
    }

    private static let cartonImage: CGImage? = {
        guard let url = Bundle.main.url(forResource: "RascalBox", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }()

    private static let denFrame = CGRect(x:56, y:17, width:242, height:147)
    // The inner corrugated edge is 51.5% of the way down the original image.
    static let denFloor = denFrame.minY + 4
    static let denRim = denFrame.minY + denFrame.height * 0.485

    static func carton(in c: CGContext, front: Bool, opacity: CGFloat) {
        guard opacity > 0, let cartonImage else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setAlpha(opacity)
        c.interpolationQuality = .high
        // The feline passes behind the near wall, but above the outward side
        // flaps. The image's own corrugated lip is the only foreground seam.
        let panel = front ? CGRect(x:denFrame.minX, y:denFrame.minY, width:denFrame.width, height:denRim-denFrame.minY)
                          : CGRect(x:denFrame.minX, y:denRim, width:denFrame.width, height:denFrame.maxY-denRim)
        c.setShouldAntialias(false)
        c.clip(to:panel)
        c.draw(cartonImage,in:denFrame)
    }

    private static func gum(_ b:Brush,_ a:CGFloat,_ t:CGFloat) {
        if t<0.63 {
            let size=2+24*a
            let shell=CGPath(ellipseIn:CGRect(x:-size,y:-1.75*size,width:2*size,height:1.84*size),transform:nil)
            b.enamel(0xFDDBBD,0xDF8897,0xA65D70,shape:shell)
            if size>8 {
                b.curve(pt(-size*0.62,-size*0.6),pt(-size*0.57,-size*0.31),pt(-size*0.32,-size*0.26),0xFFF1DE,1.7)
                b.ellipse(size*0.43,-size*1.39,size*0.12,size*0.10,0xF2B1A8)
            }
        } else if t<0.80 {
            let pop=phase(t,0.63,0.79)
            b.c.saveGState(); b.c.setAlpha(1-pop)
            for i in 0..<7 {
                let angle=CGFloat(i)*2 * .pi / 7
                b.local((17+17*pop)*cos(angle),-18+(14+12*pop)*sin(angle),angle+0.6) {
                    b.curve(pt(-3,-1),pt(1,2.5),pt(4,-1),0xE69CA6,2.1)
                }
            }
            b.c.restoreGState()
        }
        if t>0.635 && t<0.87 {
            let wipe=phase(t,0.76,0.85)
            b.c.saveGState(); b.c.setAlpha(1-wipe)
            b.curve(pt(-2,-3),pt(5,-7-5*wipe),pt(1+8*wipe,-12-7*wipe),0xE69CA6,1.8)
            b.c.restoreGState()
        }
    }

    private static func stampPaper(_ b:Brush,printed:Bool) {
        b.box(201,56,23,9,2.3,0x647974,ink)
        b.box(203,60,19,5,1.9,0x9E4436,ink)
        b.line(204,63.5,219,63.5,0xC77C5E,0.7)
        b.poly([pt(162,62),pt(190,64),pt(205,54),pt(170,50)],0xD8B38D,ink)
        b.poly([pt(162,64),pt(190,66),pt(205,56),pt(170,52)],paper,ink)
        b.line(169,60,175,61,0xB9AC92,0.6)
        if printed {
            b.local(185,59,0.09) {
                b.box(-6,-4.4,12,8.8,1.7,0xB95240)
                b.pawPrint(0,0,0.83,paper)
            }
        }
    }

    private static func stamp(_ b:Brush) {
        let wood=CGMutablePath()
        wood.move(to:pt(-5,1));wood.addQuadCurve(to:pt(-4,13),control:pt(-3,8))
        wood.addQuadCurve(to:pt(5,13),control:pt(0,21));wood.addQuadCurve(to:pt(5,1),control:pt(4,6));wood.closeSubpath()
        b.enamel(0xEAB47F,0xA66444,ink,shape:wood)
        b.box(-10,-6,20,9,2,0x9B624B,ink); b.box(-10,-7.4,20,2.8,0.7,0xAE5241,ink)
        b.line(-6,0.9,6,0.9,0xE5B585,0.9)
    }

    private static func bookmark(_ b:Brush,_ pull:CGFloat) {
        // The ribbon passes between two leaves; the second leaf occludes its lower end.
        b.poly([pt(-20,-10),pt(-19,16),pt(12,17),pt(18,-7)],0x8F5E45,ink)
        b.poly([pt(-18,-8),pt(-17,14),pt(11,15),pt(16,-6)],cream,ink)
        let high: CGFloat = 16 + 27*pull
        let pinch: CGFloat = 7 + 17*pull
        let x: CGFloat = 16 + 2*pull
        // A fabric loop sticks out on the left for the cat's fingers; the
        // long woven stripe and two copper fish-tail lobes stay visible above.
        b.curve(pt(x-4,pinch-3),pt(0,pinch-5),pt(2,pinch),0x395F59,2.1)
        b.curve(pt(2,pinch),pt(1,pinch+4),pt(x-4,pinch+2),0xAECCAF,1.8)
        b.poly([pt(6,-4),pt(x-4.5,high),pt(x+4.5,high),pt(14,-4)],0x448D83,navy)
        b.line(x+1,high-2,11,5,0xB8D6A9,0.85)
        let tail=CGMutablePath()
        tail.move(to:pt(x-3.8,high-1))
        tail.addQuadCurve(to:pt(x-11.5,high+12),control:pt(x-10,high+4))
        tail.addQuadCurve(to:pt(x+0.5,high+6),control:pt(x-3,high+12))
        tail.addQuadCurve(to:pt(x+13,high+13.5),control:pt(x+7,high+13.5))
        tail.addQuadCurve(to:pt(x+4.5,high-1),control:pt(x+12,high+5))
        tail.closeSubpath()
        b.enamel(0xF8BE78,0xBF6845,ink,shape:tail)
        b.line(x-2,high+1,x-7,high+8,0x9C533F,0.85)
        b.line(x+2,high+1,x+8,high+9,0xA35A3D,0.85)
        b.poly([pt(-17,-10),pt(-16,6),pt(13,7),pt(18,-7)],paper,ink)
        b.line(-11,-2,8,-1,0xBBA887,0.85)
        b.line(-11,-5,4,-4,0xCDBDA0,0.7)
    }

    private static func book(_ b:Brush,_ flip:CGFloat) {
        b.poly([pt(-30,8),pt(-3,6),pt(27,9),pt(29,-5),pt(0,-10),pt(-30,-6)],0x487C72,ink)
        b.poly([pt(-28,10),pt(-1,7),pt(0,-7),pt(-28,-4)],cream,ink)
        b.poly([pt(-1,7),pt(26,10),pt(27,-3),pt(0,-7)],paper,ink)
        for side in [-1.0,1.0] {
            for i in 0...2 {
                b.line(5*side,3-CGFloat(i)*2.7,side*(i==2 ? 16:22),5-CGFloat(i)*2.7,0xBFA98A,0.65)
            }
        }
        let x=25*cos(.pi*flip), lift=19*sin(.pi*flip)
        let leaf=CGMutablePath()
        leaf.move(to:pt(0,-6))
        leaf.addQuadCurve(to:pt(x,lift-3),control:pt(x*0.55,lift-2))
        leaf.addQuadCurve(to:pt(x-1,lift+9),control:pt(x+1,lift+4))
        leaf.addQuadCurve(to:pt(-1,7),control:pt(x*0.47,lift+9));leaf.closeSubpath()
        b.enamel(flip<0.5 ? 0xFFFBDF:0xF5E3C1,0xE9D4AF,0xA08C70,shape:leaf)
        if abs(x)>9 {
            b.curve(pt(x*0.13,1+lift*0.22),pt(x*0.55,lift+2),pt(x*0.86,lift+2.4),0xC6B093,0.65)
        }
    }

    private static func magnifier(_ b:Brush,_ pose:RascalVignette.Pose) {
        b.local(11,-10,0.70) {
            b.box(-2.6,-10.5,5.2,17,2,0xA56B48,ink)
            b.box(-2.8,3,5.6,4,1,gold,ink)
        }
        let lens=CGPath(ellipseIn:CGRect(x:-14,y:-14,width:28,height:28),transform:nil)
        b.enamel(0xF6D391,0xA77A42,ink,shape:lens)
        let glass=CGPath(ellipseIn:CGRect(x:-11,y:-11,width:22,height:22),transform:nil)
        b.enamel(0xDEEEE2,0x8EBCB6,navy,shape:glass)
        b.c.saveGState(); b.c.addPath(glass); b.c.clip()
        // Show the magnified real trail in the glass, registered to the marks on the desktop.
        let angle=pose.rotation
        let cx=pose.origin.x, cy=pose.origin.y
        for i in 0..<4 {
            let mark = trailMark(i, pose)
            let dx=mark.x-cx,dy=mark.y-cy
            b.pawPrint((dx*cos(angle)+dy*sin(angle))*1.3,(-dx*sin(angle)+dy*cos(angle))*1.3,1.08,0x9B836A)
        }
        b.curve(pt(-8,3),pt(-8,8),pt(-3,9),0xFAF6DF,1.4)
        b.c.restoreGState()
    }

    private static func firefly(_ b:Brush,_ t:CGFloat) {
        let glow=0.68+0.32*cos(t*8 * .pi)
        b.c.saveGState()
        if let gradient=CGGradient(colorsSpace:space,colors:[color(0xFFCB49,0.55*glow),color(0xFFCB49,0)] as CFArray,locations:nil) {
            b.c.drawRadialGradient(gradient,startCenter:pt(2,0),startRadius:0,endCenter:pt(2,0),endRadius:15+3*glow,options:[])
        }
        b.c.restoreGState()
        b.local(0,0,0.48*sin(t*11)) {
            let flutter=2.4+3.0*abs(sin(t*43))
            b.ellipse(-7,0,8,flutter,0xD7E6CC,navy); b.ellipse(-2,2,6,flutter+1,0xD7E6CC,navy)
            b.ellipse(-4,-1.8,8,4,navy);b.ellipse(0.8,-1.8,5,4.2,0xF8C953,0xBA8D40)
            b.ellipse(-5,0,3.5,3.5,ink)
        }
    }
}
