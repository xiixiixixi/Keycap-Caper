import Foundation

struct PlushPlate: Equatable {
    var scene: Int
    var index: Int
    var file: String { "\(scene)-\(index)" }
}

struct PlushMotion {
    enum Mode { case all, one, live }
    static let order = [5, 1, 3, 4, 2, 6, 7, 8]
    static let titles = [
        "跟我互动", "急眼敲键盘", "歪头挪鼠标", "仰头大口喘", "偷走大键帽",
        "伏低扑键帽", "趴窗抓光标", "纸箱躲猫猫", "扑萤火虫",
    ]
    static let beats: [Double] = [
        0, 0.40, 0.72, 1, 1.25, 1.47, 1.67, 1.86, 2.04, 2.21, 2.37, 2.515, 2.66, 2.80, 2.94, 3.08, 3.22,
        3.36, 3.50, 3.64, 3.78, 3.92, 4.07, 4.25, 4.55, 4.80,
    ]
    private(set) var mode = Mode.all
    private(set) var scene = 5
    private(set) var paused = false
    private(set) var slow = false
    private(set) var elapsed = 0.0
    private(set) var beat: Int?
    private var last = 0.0
    private var tempo = TypingTempo()
    private var lastTap = -Double.infinity
    private var fast = false
    private var right = false
    private var lastMouse = -Double.infinity
    private var direction = 22
    private var strikeIndex = 0
    var interactive: Bool { mode == .live }
    var progress: Double { interactive && scene == 0 ? 0 : min(1, elapsed / 5) }

    mutating func begin(_ target: Int, all: Bool = false, now: Double) {
        mode = target == 0 ? .live : (all ? .all : .one)
        scene = target
        beat = nil
        elapsed = 0
        last = now
        paused = false
        fast = false
        tempo = TypingTempo()
        lastTap = -.infinity
        lastMouse = -.infinity
        strikeIndex = 0
    }
    mutating func pause(now: Double) {
        if interactive {
            begin(5, all: true, now: now)
            return
        }
        last = now
        paused.toggle()
    }
    mutating func changeSpeed() { slow.toggle() }
    mutating func next(now: Double) {
        let i = Self.order.firstIndex(of: scene) ?? -1
        begin(Self.order[(i + 1) % Self.order.count], all: mode == .all, now: now)
    }
    mutating func tap(_ screenRight: Bool, now: Double, counts: Bool = true) {
        if !interactive { begin(0, now: now) }
        if !counts || now - lastTap > 0.46 || scene == 3 {
            tempo = TypingTempo()
            fast = false
        }
        if counts { tempo.strike(right: screenRight, at: now) }
        let urge = tempo.pose(at: now).urgency
        // Use separate thresholds so small changes in tempo do not toggle the pose.
        if urge > 0.27 { fast = true } else if urge < 0.16 { fast = false }
        lastTap = now
        right = screenRight
        strikeIndex = (strikeIndex + 1) % 10
        scene = 0
        lastMouse = -.infinity
    }
    mutating func point(_ cell: Int, moved: Bool, now: Double, wheel: Bool = false) {
        direction = min(44, max(0, cell))
        guard interactive, moved, wheel || now - lastTap > 0.23 else { return }
        if fast || wheel { begin(0, now: now) }
        lastMouse = now
    }
    mutating func advance(_ now: Double) -> PlushPlate {
        beat = nil
        let dt = min(0.10, max(0, now - last))
        last = now
        if !paused { elapsed += dt * (slow && !interactive ? 0.5 : 1.0) }
        if !interactive {
            if elapsed >= 5.25 {
                if mode == .all {
                    if scene == Self.order.last { begin(0, now: now) } else { next(now: now) }
                } else {
                    begin(scene, now: now)
                }
            }
            if !interactive {
                if scene == 1 && !paused {
                    beat = Self.beats.lastIndex(where: {
                        $0 <= elapsed && $0 > elapsed - dt * (slow ? 0.5 : 1)
                    })
                }
                return PlushPlate(scene: scene, index: min(149, Int(elapsed * 30)))
            }
        }
        let age = max(0, now - lastTap)
        if fast && age >= 0.32 && age < 5.32 {
            scene = 3
            elapsed = age - 0.32
            return PlushPlate(scene: 3, index: min(149, Int(elapsed * 30)))
        }
        scene = 0
        if fast && age < 0.32 {
            let start = Self.beats[10 + strikeIndex]
            return PlushPlate(scene: 1, index: Int((start + min(0.120, age)) * 30))
        }
        if age < 0.23 {
            return PlushPlate(scene: 0, index: (right ? 58 : 50) + min(7, Int(age * 33)))
        }
        if now - lastMouse < 0.88 { return PlushPlate(scene: 0, index: 66 + direction) }
        let blink = now.truncatingRemainder(dividingBy: 4.6)
        if blink < 0.18 {
            return PlushPlate(scene: 0, index: 45 + min(4, Int(min(blink, 0.18 - blink) * 51)))
        }
        return PlushPlate(scene: 0, index: direction)
    }
}
