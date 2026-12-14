import AppKit

/// Each vignette has an approach, a contact or release, and a return to the desk.
/// Drawings and paws are placed from the same sampled prop position.
struct RascalVignette {
    enum Trigger { case idle, click, reading }

    enum Kind: String, CaseIterable {
        case paperPlane, tea, sardines, hourglass, paperBoat, pencil
        case bell, box, gum, stamp
        case bookmark, pageTurn, magnifier, firefly

        var title: String {
            switch self {
            case .paperPlane: return "偷放纸飞机"
            case .tea: return "偷偷把杯子推远"
            case .sardines: return "撬小鱼罐头"
            case .hourglass: return "倒转沙漏"
            case .paperBoat: return "折一艘纸船"
            case .pencil: return "拦住滚走的铅笔"
            case .bell: return "敲一下叫餐铃"
            case .box: return "钻纸箱偷看"
            case .gum: return "吹破泡泡糖"
            case .stamp: return "盖一枚猫爪章"
            case .bookmark: return "藏好鱼尾书签"
            case .pageTurn: return "帮忙翻一页"
            case .magnifier: return "侦查神秘爪印"
            case .firefly: return "追窗边的萤火虫"
            }
        }

        var trigger: Trigger {
            switch self {
            case .paperPlane, .tea, .sardines, .hourglass, .paperBoat, .pencil: return .idle
            case .bell, .box, .gum, .stamp: return .click
            case .bookmark, .pageTurn, .magnifier, .firefly: return .reading
            }
        }

        var duration: TimeInterval {
            switch self {
            case .bell, .pencil, .stamp: return 3.8
            case .gum, .paperPlane, .sardines, .pageTurn: return 4.4
            case .box: return 6.2
            case .tea, .magnifier, .bookmark: return 5.0
            case .hourglass, .paperBoat, .firefly: return 5.6
            }
        }
    }

    let kind: Kind
    private let start: TimeInterval
    private var boxCatch: (time: TimeInterval, phase: CGFloat)?
    private var readingRelease: TimeInterval?
    private static let releaseDuration = 0.18

    var endsAt: TimeInterval {
        if let readingRelease { return min(start + kind.duration, readingRelease + Self.releaseDuration) }
        return boxCatch.map { $0.time + 3.12 } ?? (start + kind.duration)
    }

    var stillTime: TimeInterval {
        start + kind.duration * (kind == .box ? 0.17 : 0.5)
    }

    init(_ kind: Kind, at time: TimeInterval) {
        self.kind = kind
        start = time
    }

    mutating func stopReading(at now: TimeInterval) {
        if kind.trigger == .reading, readingRelease == nil { readingRelease = now }
    }

    /// Interrupt the peek from exactly the pose currently visible on screen.
    mutating func catchInBox(at now: TimeInterval, reducedMotion: Bool = false) -> Bool {
        guard kind == .box, now >= start, now < endsAt else { return false }
        if boxCatch != nil { return true }
        guard !reducedMotion, let held = pose(at: now),
              (0.06...0.43).contains(held.phase) || (0.64...0.94).contains(held.phase) else { return false }
        boxCatch = (now, held.phase)
        return true
    }

    struct Pose {
        let kind: Kind
        let phase: CGFloat
        let alpha: CGFloat
        var release: CGFloat = 0
        var affection = PetAffectionPose()
        var origin = CGPoint.zero
        var rotation: CGFloat = 0
        // A prop's mechanical state: folded paper, bell travel, lifted lid, etc.
        var action: CGFloat = 0
        func drawBehindPaws(in c: CGContext) {
            if kind != .box { RascalProps.draw(self, foreground:false, in:c) }
        }
        /// The window art has its own paws and eye line. Register the objects
        /// below the sill, and use the two reaches in that same recording.
        func drawOnWindow(in c: CGContext, rest: PlushPlate) {
            func up(_ a: CGFloat, _ b: CGFloat) -> CGFloat { RascalVignette.ramp(phase,a,b) }
            let restFrame = CGFloat(rest.index)
            var frame = restFrame
            var prop = self
            switch kind {
            case .pageTurn:
                let lift = up(0.02,0.17) - up(0.28,0.42)
                let catchPage = up(0.41,0.60) - up(0.71,0.91)
                frame += (48 - restFrame)*lift + (107 - restFrame)*catchPage
                prop.origin = CGPoint(x:152,y:PetShelf.pawLine - 28)
            case .bookmark:
                let hold = up(0.04,0.20) - up(0.80,0.96)
                frame += (50 + 8*action - restFrame)*hold
                prop.origin = CGPoint(x:184,y:PetShelf.pawLine - 27 + origin.y - 63)
            case .magnifier:
                let hold = up(0.03,0.19) - up(0.79,0.96)
                frame += (49 - restFrame)*hold
                prop.origin = RascalProps.windowLens(at: action)
                prop.rotation = 0.84 + 0.9*action
            default: break
            }
            prop.drawBehindPaws(in: c)
            frame += (restFrame-frame)*release
            PlushArt.draw(PlushPlate(.reading, Int(frame.rounded())), in: c)
            if kind == .bookmark {
                // The top of the ribbon passes in front of the fur as it's lifted.
                c.saveGState()
                c.addRect(CGRect(x:195, y:PetShelf.pawLine - 10, width:33, height:50))
                c.addRect(CGRect(x:187, y:prop.origin.y + 15 + 27*action, width:42, height:23))
                c.clip()
                prop.drawBehindPaws(in: c)
                c.restoreGState()
            }
        }

        func drawFeature(in c: CGContext, rest: PlushPlate, perched: Bool) {
            let intro = 0.34
            let edge = min(min(phase, 1-phase)*kind.duration, intro*(1-release))
            let progress = (phase*kind.duration - intro) / (kind.duration - 2*intro)
            let plate = PlushPlate.animated(kind == .box ? .box : .firefly, progress:progress)
            guard edge < intro else {
                PlushArt.draw(plate, in: c, perched: perched)
                return
            }
            c.saveGState()
            defer { c.restoreGState() }
            if kind == .box {
                // Lift the empty box from the same recording between the arms
                // and paws, then match its rim and the peeking cat at full height.
                let rise = RascalVignette.ramp(edge, 0, intro)
                let dx = -10*rise, dy = -20*rise
                let look = PlushPlate.eyes(x: -rise, y: -0.3*rise, blink: 0)
                c.translateBy(x:dx,y:dy)
                c.saveGState()
                c.clip(to: CGRect(x:0,y:65*rise*rise,width:320,height:250))
                PlushArt.draw(PlushPlate(.props,look), in:c)
                PlushArt.draw(PlushPlate(.props,55), in:c)
                c.restoreGState()
                let left = CGPoint(x:133,y:66 + 54*rise)
                let right = CGPoint(x:195 + 2*rise,y:left.y)
                PlushArt.wrist(in:c, right:false, to:left)
                PlushArt.wrist(in:c, right:true, to:right)
                c.saveGState()
                c.translateBy(x:-dx,y:-dy - 110*(1-rise))
                PlushArt.draw(PlushPlate(.box, 81), in:c)
                c.restoreGState()
                PlushArt.paw(in:c, right:false, at:left, grip:0)
                PlushArt.paw(in:c, right:true, at:right, grip:0)
                return
            }
            // Track the light, gather at the edge, then spring out with one
            // continuous silhouette. The reverse motion settles back on the sill.
            let crouch = RascalVignette.ramp(edge, 0, 0.19)
            if edge < 0.19 {
                if perched {
                    PlushArt.draw(rest, in:c)
                } else {
                    let eyes = PlushPlate.eyes(x:-crouch, y:crouch, blink:0)
                    c.saveGState()
                    c.clip(to:CGRect(x:0,y:0,width:320,height:63))
                    PlushArt.draw(PlushPlate(.props,eyes), in:c)
                    PlushArt.draw(PlushPlate(.props,55), in:c)
                    c.restoreGState()
                    c.saveGState()
                    c.clip(to:CGRect(x:0,y:62.5,width:320,height:180))
                    c.translateBy(x:-15*crouch,y:-41*crouch)
                    PlushArt.draw(PlushPlate(.props,eyes), in:c)
                    c.restoreGState()
                    PlushArt.paw(in:c, right:false, at:CGPoint(x:133,y:66), grip:0)
                    PlushArt.paw(in:c, right:true, at:CGPoint(x:195,y:66), grip:0)
                }
                var fly = Pose(kind:.firefly, phase:phase, alpha:crouch)
                fly.origin = CGPoint(x:(perched ? 108 : 84)-15*(1-crouch),y:152+13*(1-crouch))
                fly.drawBehindPaws(in:c)
            } else {
                let lift = 1 - RascalVignette.ramp(edge, 0.19, intro)
                let floor = perched ? PetShelf.pawLine : 17
                c.translateBy(x:160+5*lift,y:floor)
                c.scaleBy(x:1-0.05*lift,y:1-0.15*lift)
                c.translateBy(x:-160,y:-floor)
                PlushArt.draw(plate, in:c, perched:perched)
            }
        }
        func world(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * cos(rotation) - y * sin(rotation),
                    y: origin.y + x * sin(rotation) + y * cos(rotation))
        }
    }

    static func ramp(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let x = min(1, max(0, (t-a)/(b-a)))
        return x*x*(3-2*x)
    }

    func pose(at time: TimeInterval) -> Pose? {
        let t = CGFloat((time-start)/kind.duration)
        guard t >= 0, time < endsAt else { return nil }
        if let caught = boxCatch, time >= caught.time {
            // Duck from whichever peek was clicked, hold below the rim, then look out again.
            let u = CGFloat((time - caught.time) / (endsAt - caught.time))
            let hide = Self.ramp(u, 0, 0.24)
            let peek = Self.ramp(u, 0.41, 1)
            let phase = caught.phase + (0.54 - caught.phase) * hide + 0.46 * peek
            return Pose(kind: .box, phase: phase, alpha: 1)
        }
        func up(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Self.ramp(t,a,b) }
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            up(a,b)*(1-up(c,d))
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
        func mix(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat) -> CGPoint {
            pt(a.x+(b.x-a.x)*w,a.y+(b.y-a.y)*w)
        }
        let release = readingRelease.map { Self.ramp(time - $0, 0, Self.releaseDuration) } ?? 0
        let weight = beat(0,0.12,0.87,1)*(1-release)
        var p = Pose(kind:kind, phase:t, alpha:weight, release:release)
        let l0 = pt(133,51), r0 = pt(182,51)
        var l = l0, r = r0
        var look = CGVector(dx:0.63,dy:-0.83)
        var tilt: CGFloat = -0.06, lift: CGFloat = 0, blink: CGFloat = 0

        switch kind {
        case .paperPlane:
            let wind = beat(0.12,0.30,0.33,0.46), throwIt = up(0.34,0.89)
            p.origin = pt(198-10*wind+87*throwIt,88+8*wind+37*sin(.pi*throwIt)+16*throwIt)
            // The nose pitches up as paper catches the air, then dips into a glide.
            p.rotation = 0.18+0.24*wind+0.42*sin(2 * .pi*throwIt)*(1-throwIt)-0.48*throwIt
            // Follow the trailing fold until release. The point and both wings stay visible.
            r = mix(p.world(-22,-10),pt(200,96),up(0.43,0.51))
            r = mix(r,r0,up(0.51,0.72))
            look = CGVector(dx:0.38+0.6*throwIt,dy:-0.68+0.82*sin(.pi*throwIt))
            lift = 3*wind-3*beat(0.36,0.43,0.47,0.65)
            tilt = 0.09*wind-0.1*throwIt
        case .tea:
            let nudge = up(0.24, 0.34)
            let shove = up(0.46, 0.62)
            p.origin = pt(215 + 5*nudge + 14*shove, 65)
            let touch = beat(0.11, 0.23, 0.34, 0.40) + beat(0.39, 0.45, 0.62, 0.69)
            r = mix(r0, p.world(-31, 2), touch)
            let listen = up(0.64, 0.73)
            look = CGVector(dx: 0.86 - 1.65*listen, dy: -0.88 + 1.25*listen)
            tilt = -0.065*touch + 0.07*listen
            blink = 0.85*beat(0.63, 0.65, 0.66, 0.70)
        case .sardines:
            let pry = up(0.19,0.53), release = beat(0.55,0.61,0.63,0.76)
            p.origin = pt(201,61)
            let snap = max(0,t-0.52)
            p.rotation = 0.07*sin(84*snap)*exp(-16*snap)
            p.action = pry
            r = mix(p.world(8,8),p.world(-14,27),pry)
            r.y += 5*release
            l = mix(l0,p.world(-26,-2),beat(0.12,0.26,0.66,0.85))
            lift = -4*pry+7*release
            blink = 0.85*beat(0.51,0.54,0.56,0.60)
            look = CGVector(dx:0.77-0.56*pry,dy:-0.95+0.3*release)
        case .hourglass:
            p.origin = pt(185,80+5*beat(0.15,0.3,0.54,0.7))
            p.action = up(0.42,0.93)
            p.rotation = .pi*up(0.20,0.43)
            let turn = beat(0.07,0.19,0.53,0.71)
            // Both paws stay on the outside of the frame as it turns between them.
            let roll = sin(p.rotation)
            let spread = 24 + 5*roll
            r = mix(r0,pt(p.origin.x+spread,p.origin.y-4+7*roll),turn)
            l = mix(l0,pt(p.origin.x-spread,p.origin.y-4-7*roll),turn)
            tilt = 0.09*turn-0.11*up(0.52,0.75)
            look = CGVector(dx:0.37,dy:-0.49-0.4*p.action)
        case .paperBoat:
            let first = up(0.15,0.38), last = up(0.43,0.63), sail = up(0.69,0.94)
            p.origin = pt(164+46*sail,79+2*sin(sail * .pi * 2))
            p.rotation = 0.08*sin(sail * .pi * 2)
            p.action = (first+last)/2
            l = mix(p.world(-32,-6),p.world(-18,6),beat(0.12,0.29,0.32,0.47))
            r = mix(p.world(32,-6),p.world(20,6),beat(0.4,0.55,0.59,0.69))
            // Push the stern, then let the boat coast past the resting paw.
            l = mix(l,l0,up(0.77,0.86))
            r = mix(r,r0,up(0.62,0.72))
            look = CGVector(dx: -0.25+0.57*last+0.52*sail,dy:-0.92)
            tilt = 0.085*first-0.16*last
        case .pencil:
            let roll = up(0.17,0.58), back = up(0.62,0.78)
            let afterCatch = max(0,t-0.63)
            let rock = sin(59*afterCatch)*exp(-13*afterCatch)
            p.origin = pt(159+55*roll-14*back+3*rock,66-5*roll+3*back)
            p.rotation = -0.06-0.15*roll+0.10*back+0.09*rock
            p.action = roll
            let swat = beat(0.45,0.57,0.69,0.84)
            r = mix(pt(183,71),p.world(5,0),swat)
            l = mix(l0,pt(146,64),beat(0.08,0.16,0.20,0.28))
            look = CGVector(dx:-0.12+0.98*roll,dy:-0.9)
        case .bell:
            let ping = beat(0.19,0.25,0.26,0.32)+beat(0.46,0.51,0.52,0.57)
            p.origin = pt(205,62)
            p.action = ping
            let reach = beat(0.075,0.175,0.57,0.74)
            r = mix(r0,p.world(0,27-5*ping+4*beat(0.32,0.4,0.57,0.7)),reach)
            look = CGVector(dx:0.51+0.45*up(0.56,0.70),dy:-0.9+1.35*up(0.56,0.70))
            blink = 0.68*beat(0.50,0.53,0.54,0.60)
            tilt = -0.1+0.16*up(0.56,0.74)
        case .box, .firefly:
            return p
        case .gum:
            let inflate = up(0.15,0.61), pop = up(0.615,0.63)
            p.origin = pt(159,130); p.action = inflate*(1-pop)
            let jump = beat(0.61,0.65,0.67,0.78)
            let wipe = beat(0.72,0.80,0.83,0.94)
            r = mix(mix(r0,pt(189,82),jump),pt(162+6*up(0.79,0.85),109),wipe)
            l = mix(l0,pt(126,79),jump)
            blink = 0.98*jump; lift = 4*jump
            look = CGVector(dx:-0.08,dy:-0.78+0.67*pop)
        case .stamp:
            let ink = beat(0.10,0.16,0.19,0.25), push = beat(0.39,0.49,0.54,0.66)
            let cross = up(0.24,0.37)
            p.origin = pt(212-27*cross+14*up(0.64,0.82),82-12*ink-15*push+5*up(0.62,0.80))
            p.rotation = -0.09*sin(.pi*cross)
            p.action = push
            r = p.world(2,14)
            l = mix(l0,pt(167,55),beat(0.14,0.29,0.50,0.67))
            tilt = -0.09*push; lift = -3.5*push
            look = CGVector(dx:0.52-0.35*up(0.53,0.72),dy:-0.73-0.24*up(0.53,0.72))
        case .bookmark:
            let pull = beat(0.21,0.43,0.59,0.80)
            let tug = 1.25*beat(0.33,0.36,0.38,0.42)
            p.origin = pt(202,63+tug)
            p.rotation = 0.04*tug
            p.action = pull
            // Pinch the little loop sewn to the left edge. The long ribbon and
            // forked tail remain outside the paw as it draws them from the page.
            let hold = beat(0.14,0.22,0.77,0.87)
            r = mix(r0,p.world(1,7+17*pull),hold)
            l = mix(l0,pt(163,56),beat(0.1,0.24,0.7,0.86))
            look = CGVector(dx:0.67,dy:-0.9+0.43*pull)
            tilt = -0.075+0.15*pull
        case .pageTurn:
            let flip = up(0.17,0.65)
            p.origin = pt(172,76)
            p.action = flip
            // Trace the raised page corner. Release it just before it flattens.
            let corner = p.world(25*cos(.pi*flip)+12,19*sin(.pi*flip)+6)
            r = mix(r0,corner,beat(0.05,0.17,0.51,0.70))
            l = mix(l0,p.world(-39,-6),beat(0.06,0.16,0.67,0.83))
            look = CGVector(dx:0.63-1.19*flip,dy:-0.94)
            tilt = -0.09+0.15*flip
        case .magnifier:
            let scan = up(0.20,0.64) - 0.23*up(0.64,0.78)
            p.origin = pt(166+34*scan,76+2*sin(.pi*scan))
            p.rotation = -0.15+0.35*scan
            p.action = scan
            r = p.world(16+4*scan,-14)
            look = CGVector(dx:0.21+0.57*scan,dy:-0.77)
            tilt = -0.06-0.07*scan; lift = -3
        }
        p.affection.leftToe = mix(l0,l,weight)
        p.affection.rightToe = mix(r0,r,weight)
        p.affection.tilt = tilt*weight
        p.affection.lift = lift*weight
        p.affection.blink = blink*weight
        p.affection.gaze = CGVector(dx: min(1,max(-1,look.dx))*weight,dy: min(1,max(-1,look.dy))*weight)
        return p
    }
}
