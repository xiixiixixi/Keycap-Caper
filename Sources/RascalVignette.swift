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
    private var boxCatch: (time: TimeInterval, pose: Pose)?

    var endsAt: TimeInterval {
        boxCatch.map { $0.time + 3.12 } ?? (start + kind.duration)
    }

    var stillTime: TimeInterval {
        boxCatch.map { $0.time + (endsAt - $0.time) * 0.28 } ?? (start + kind.duration * 0.5)
    }

    init(_ kind: Kind, at time: TimeInterval) {
        self.kind = kind
        start = time
    }

    /// Interrupt the peek from exactly the pose currently visible on screen.
    mutating func catchInBox(at now: TimeInterval, reducedMotion: Bool = false) -> Bool {
        guard kind == .box, now >= start, now < endsAt else { return false }
        if boxCatch != nil { return true }
        guard let held = pose(at: reducedMotion ? stillTime : now), (0.39...0.76).contains(held.phase) else { return false }
        boxCatch = (now, held)
        return true
    }

    struct Pose {
        let kind: Kind
        let phase: CGFloat
        let alpha: CGFloat
        var affection = PetAffectionPose()
        var origin = CGPoint.zero
        var rotation: CGFloat = 0
        // A prop's mechanical state: folded paper, bell travel, lifted lid, etc.
        var action: CGFloat = 0
        var denOffset = CGVector.zero
        var denOcclusion: CGFloat = 0
        var deskOpacity: CGFloat = 1

        func drawBehindPaws(in c: CGContext) {
            if kind != .box { RascalProps.draw(self, foreground:false, in:c) }
        }
        func drawForeground(in c: CGContext) {
            if kind != .box { RascalProps.draw(self, foreground:true, in:c) }
        }

        /// Stage the near panel in front of the cat and the opening behind it.
        /// Only the cat changes position. The carton never leaves its support.
        func drawInDen(in c: CGContext, cat: (CGFloat) -> Void) {
            guard kind == .box else { cat(1); return }
            RascalProps.carton(in:c, front:false, opacity:alpha)
            c.saveGState()
            let opening = RascalProps.denFloor + (RascalProps.denRim-RascalProps.denFloor)*denOcclusion
            let lowerLimit = -64 + (opening + 64)*alpha
            c.clip(to: CGRect(x:0,y:lowerLimit,width:CatArt.size.width,height:CatArt.size.height-lowerLimit))
            c.translateBy(x:denOffset.dx,y:denOffset.dy)
            cat(deskOpacity)
            c.restoreGState()
            RascalProps.carton(in:c, front:true, opacity:alpha)
        }

        func world(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * cos(rotation) - y * sin(rotation),
                    y: origin.y + x * sin(rotation) + y * cos(rotation))
        }
    }

    private func box(at t: CGFloat) -> Pose {
        func up(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Self.ramp(t,a,b) }
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            up(a,b) * (1-up(c,d))
        }
        // Cut to the little set on a blink. A translucent cardboard wall
        // would show the cat's feet through solid paper during a crossfade.
        let stage: CGFloat = (0.157..<0.909).contains(t) ? 1 : 0
        let approachFromLeft = beat(0.085,0.193,0.286,0.477)
        let sniff = beat(0.171,0.235,0.268,0.323)
        let spring = beat(0.263,0.328,0.35,0.413)
        let enter = beat(0.30,0.462,0.761,0.874)
        let nested = beat(0.368,0.49,0.741,0.852)
        let peek = beat(0.50,0.60,0.67,0.73)
        let exitLeft = beat(0.75,0.849,0.865,0.942)
        let land = beat(0.781,0.817,0.835,0.877)
        var pose = Pose(kind:.box, phase:t, alpha:stage)
        pose.deskOpacity = 1 - beat(0,0.085,0.944,1)
        pose.denOffset = CGVector(dx:-69*approachFromLeft + 18*enter + 4*sniff - 3*peek - 61*exitLeft,
                                  dy:-5*sniff + 11*spring - 65*nested + 9*peek + 9*land)
        pose.denOcclusion = beat(0.335,0.47,0.745,0.855)
        pose.affection.tailTuck = beat(0.258,0.400,0.750,0.876)
        pose.affection.lift = -2.5*sniff
        pose.affection.tilt = -0.13*sniff + 0.075*peek
        let look = beat(0.085,0.162,0.84,0.93)
        if look > 0 {
            pose.affection.gaze = CGVector(dx:(0.92 - 1.66*up(0.46,0.55) + 1.26*up(0.61,0.71))*look,
                                          dy:(-0.88 + 1.41*nested)*look)
        }
        pose.affection.blink = max(0.90*beat(0.143,0.157,0.16,0.174),
                                   0.75*beat(0.26,0.28,0.29,0.31),
                                   0.85*beat(0.896,0.909,0.913,0.929))
        // Test the left corner with one paw while the hind feet stay outside.
        // Once the weight passes over the lip the short foreleg folds back in.
        let hook = beat(0.167,0.262,0.355,0.484)
        let follow = beat(0.276,0.366,0.383,0.474)
        let floor = 19 + 32*pose.deskOpacity
        let sidestep = beat(0.085,0.100,0.176,0.193)
        let footfall = sin(.pi * 4 * up(0.085,0.193))
        let leftFoot = max(0,footfall)*sidestep
        let rightFoot = max(0,-footfall)*sidestep
        pose.affection.rightToe = CGPoint(x:182 + 15*hook + 4*rightFoot,
                                          y:floor + (RascalProps.denRim + 4 - pose.denOffset.dy - floor)*hook + 5*rightFoot)
        pose.affection.leftToe = CGPoint(x:133 + 7*follow - 4*leftFoot,
                                         y:floor + 52*follow + 5*leftFoot)
        return pose
    }

    private func caughtBox(_ held: Pose, progress t: CGFloat) -> Pose {
        let duck = Self.ramp(t,0.065,0.21)
        let reappear = Self.ramp(t,0.34,0.60)
        let out = Self.ramp(t,0.70,0.85)
        var pose = Pose(kind:.box, phase:held.phase, alpha:t < 0.909 ? 1 : 0)
        let hiddenY: CGFloat = -151
        let sneakY: CGFloat = -59
        let exitLeft = Self.ramp(t,0.71,0.845)*(1-Self.ramp(t,0.865,0.942))
        let dip = held.denOffset.dy + (hiddenY-held.denOffset.dy)*duck
        pose.denOffset = CGVector(dx:(held.denOffset.dx - 4*reappear)*(1-out) - 61*exitLeft,
                                  dy:(dip + (sneakY-hiddenY)*reappear)*(1-out))
        pose.denOcclusion = (held.denOcclusion + (1-held.denOcclusion)*duck)*(1-out)
        pose.deskOpacity = Self.ramp(t,0.944,1)
        pose.affection = held.affection
        let floor = 19 + 32*pose.deskOpacity
        if let toe = held.affection.leftToe { pose.affection.leftToe = CGPoint(x:toe.x+(133-toe.x)*duck,y:toe.y+(floor-toe.y)*duck) }
        if let toe = held.affection.rightToe { pose.affection.rightToe = CGPoint(x:toe.x+(182-toe.x)*duck,y:toe.y+(floor-toe.y)*duck) }
        pose.affection.tailTuck = (held.affection.tailTuck + (1-held.affection.tailTuck)*duck)*(1-out)
        pose.affection.lift *= 1-duck
        pose.affection.tilt = (held.affection.tilt*(1-duck) + 0.09*reappear)*(1-out)
        let look = held.affection.gaze ?? .zero
        let side: CGFloat = look.dx < 0 ? 0.86 : -0.86
        let watch = Self.ramp(t,0.01,0.085)
        pose.affection.gaze = out >= 1 ? nil : CGVector(dx:(look.dx+(side-look.dx)*watch)*(1-out),
                                                       dy:(look.dy+(0.70-look.dy)*duck)*(1-out))
        pose.affection.blink = max(held.affection.blink*(1-duck),
                                   0.85*Self.ramp(t,0.896,0.909)*(1-Self.ramp(t,0.913,0.929)))
        return pose
    }

    static func ramp(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let x = min(1, max(0, (t-a)/(b-a)))
        return x*x*(3-2*x)
    }

    func pose(at time: TimeInterval) -> Pose? {
        let t = CGFloat((time-start)/kind.duration)
        guard t >= 0, time < endsAt else { return nil }
        if let caught = boxCatch, time >= caught.time {
            return caughtBox(caught.pose, progress: CGFloat((time - caught.time)/(endsAt - caught.time)))
        }
        func up(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Self.ramp(t,a,b) }
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            up(a,b)*(1-up(c,d))
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
        func mix(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat) -> CGPoint {
            pt(a.x+(b.x-a.x)*w,a.y+(b.y-a.y)*w)
        }
        let weight = beat(0,0.12,0.87,1)
        var p = Pose(kind:kind, phase:t, alpha:weight)
        let l0 = pt(133,51), r0 = pt(182,51)
        var l = l0, r = r0
        var look = CGVector(dx:0.63,dy:-0.83)
        var tilt: CGFloat = -0.06, lift: CGFloat = 0, blink: CGFloat = 0

        switch kind {
        case .paperPlane:
            let wind = beat(0.12,0.30,0.33,0.46), throwIt = up(0.34,0.89)
            p.origin = pt(190-10*wind+95*throwIt,83+8*wind+42*sin(.pi*throwIt)+20*throwIt)
            // The nose pitches up as paper catches the air, then dips into a glide.
            p.rotation = 0.18+0.24*wind+0.42*sin(2 * .pi*throwIt)*(1-throwIt)-0.48*throwIt
            r = mix(p.world(-10,-3),pt(198,91),up(0.34,0.43))
            r = mix(r,r0,up(0.46,0.69))
            look = CGVector(dx:0.38+0.6*throwIt,dy:-0.68+0.82*sin(.pi*throwIt))
            lift = 3*wind-3*beat(0.36,0.43,0.47,0.65)
            tilt = 0.09*wind-0.1*throwIt
        case .tea:
            let nudge = up(0.24, 0.34)
            let shove = up(0.46, 0.62)
            p.origin = pt(207 + 5*nudge + 14*shove, 65)
            let touch = beat(0.11, 0.23, 0.34, 0.40) + beat(0.39, 0.45, 0.62, 0.69)
            r = mix(r0, p.world(-15, 3), touch)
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
            l = mix(l0,p.world(-17,-1),beat(0.12,0.26,0.66,0.85))
            lift = -4*pry+7*release
            blink = 0.85*beat(0.51,0.54,0.56,0.60)
            look = CGVector(dx:0.77-0.56*pry,dy:-0.95+0.3*release)
        case .hourglass:
            p.origin = pt(185,80+5*beat(0.15,0.3,0.54,0.7))
            p.action = up(0.42,0.93)
            p.rotation = .pi*up(0.20,0.43)
            let turn = beat(0.14,0.23,0.42,0.56)
            r = mix(p.world(11,0),pt(198,84),turn)
            l = mix(l0,pt(171,84),turn)
            tilt = 0.09*turn-0.11*up(0.52,0.75)
            look = CGVector(dx:0.37,dy:-0.49-0.4*p.action)
        case .paperBoat:
            let first = up(0.15,0.38), last = up(0.43,0.63), sail = up(0.69,0.94)
            p.origin = pt(164+41*sail,71+2*sin(sail * .pi * 2))
            p.rotation = 0.08*sin(sail * .pi * 2)
            p.action = (first+last)/2
            l = mix(p.world(-19,-3),p.world(-4,9),beat(0.12,0.29,0.32,0.47))
            l = mix(l,l0,sail)
            r = mix(p.world(18,-3),p.world(3,12),beat(0.4,0.55,0.59,0.69))
            // On the final crease the right paw slides the finished hull away,
            // then lets it coast instead of following it off the desk.
            r = mix(r,pt(171+22*up(0.66,0.75),65),beat(0.64,0.69,0.75,0.80))
            r = mix(r,r0,up(0.76,0.89))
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
            r = mix(r0,p.world(0,22-8*ping+4*beat(0.32,0.4,0.57,0.7)),reach)
            look = CGVector(dx:0.51+0.45*up(0.56,0.70),dy:-0.9+1.35*up(0.56,0.70))
            blink = 0.68*beat(0.50,0.53,0.54,0.60)
            tilt = -0.1+0.16*up(0.56,0.74)
        case .box:
            return box(at: t)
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
            l = mix(l0,pt(176,56),beat(0.1,0.24,0.7,0.86))
            tilt = -0.075+0.15*pull
        case .pageTurn:
            let flip = up(0.17,0.65)
            p.origin = pt(181,65)
            p.action = flip
            r = mix(p.world(26,2),p.world(-15,4+14*sin(.pi*flip)),flip)
            l = p.world(-22,-2)
            look = CGVector(dx:0.63-1.19*flip,dy:-0.94)
            tilt = -0.09+0.15*flip
        case .magnifier:
            let scan = up(0.20,0.64) - 0.23*up(0.64,0.78)
            p.origin = pt(174+32*scan,78+5*sin(.pi*scan))
            p.rotation = -0.15+0.35*scan
            r = p.world(12,-12)
            look = CGVector(dx:0.21+0.57*scan,dy:-0.77)
            tilt = -0.06-0.07*scan; lift = -3
        case .firefly:
            let dodge = beat(0.40,0.47,0.55,0.71)
            p.origin = pt(224-35*sin(.pi*t*1.85)+16*dodge,94+23*sin(.pi*t*2.4)+14*t+13*dodge)
            let reach = beat(0.25,0.40,0.45,0.61)
            r = mix(r0,pt(198,101),reach)
            look = CGVector(dx:(p.origin.x-156)/68,dy:(p.origin.y-130)/42)
            tilt = -0.1*sin(.pi*t*2); lift = 2*reach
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
