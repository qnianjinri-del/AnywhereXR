import Foundation
import simd

/// A finger in one common coordinate frame. Units are metres. ARKit may infer
/// the distal joints behind the knuckles of a closed fist.
struct DigitChain {
    let mcp, pip, dip, end: SIMD3<Float>
    init(_ mcp: SIMD3<Float>, _ pip: SIMD3<Float>, _ dip: SIMD3<Float>, _ end: SIMD3<Float>) {
        self.mcp = mcp; self.pip = pip; self.dip = dip; self.end = end
    }

    /// 0 for an extended finger, 1 for a folded finger. Bone ratios keep the
    /// decision independent of hand size, hand orientation and viewing angle.
    func closure(wrist: SIMD3<Float>) -> Float? {
        let a = pip - mcp, b = dip - pip, c = end - dip, axis = mcp - wrist
        let la = simd_length(a), lb = simd_length(b), lc = simd_length(c), span = simd_length(axis)
        let length = la + lb + lc
        guard (0.032 ... 0.154).contains(length), (0.029 ... 0.158).contains(span),
              la > 0.006, lb > 0.004, lc > 0.003 else { return nil }
        let forward = simd_dot((end - mcp) / length, axis / span)
        let folded = 1 - simd_length(end - mcp) / length
        let bend = 1 - simd_dot(a / la, c / lc)
        func sat(_ x: Float) -> Float { min(1, max(0, x)) }
        return 0.46 * sat((0.72 - forward) / 0.80)
             + 0.32 * sat((bend - 0.25) / 1.45)
             + 0.22 * sat((folded - 0.04) / 0.39)
    }
}

/// Separated from ARKit so sensor dropouts and mirrored poses are testable.
struct PalmShape {
    let grip: Float
    let openness: Float
    let width: Float

    init?(wrist: SIMD3<Float>, index: DigitChain, middle: DigitChain,
          ring: DigitChain, little: DigitChain) {
        let width = simd_distance(index.mcp, little.mcp)
        guard (0.025 ... 0.112).contains(width) else { return nil }
        let i = index.closure(wrist:wrist)
        let values = [i, middle.closure(wrist:wrist), ring.closure(wrist:wrist),
                      little.closure(wrist:wrist)].compactMap { $0 }.sorted()
        guard values.count >= 3 else { return nil }
        self.width = width
        // Three bent fingers, but do not treat pointing as a steering grip.
        let three = values[values.count - 3]
        grip = min(three, min(1, (i ?? three) * 1.5))
        // A relaxed thumb or a single curved finger is fine for swiping.
        openness = 1 - values[2]
    }
}

/// Stable palm references in cockpit space. +x is driver's right, +y up.
/// Neither direction is derived from a fingertip that moves as the hand closes.
struct WheelHand {
    var position: SIMD2<Float>
    var knuckles: SIMD2<Float>
    var palmAxis: SIMD2<Float>

    init(_ position: SIMD2<Float>, _ knuckles: SIMD2<Float>, _ palmAxis: SIMD2<Float>) {
        self.position = position
        self.knuckles = knuckles
        self.palmAxis = palmAxis
    }

    var usable: Bool {
        position.x.isFinite && position.y.isFinite &&
        simd_length_squared(position) < 400
    }
}

/// Positive angles turn right. Grip acquisition defines neutral independently
/// of chair height, arm length, and where a person's hands happen to rest.
struct DirectWheel {
    private var leftBase: WheelHand?
    private var rightBase: WheelHand?
    private var initial: Float = 0
    private(set) var radians: Float = 0
    private(set) var hands = 0
    private var last: Double?
    static let stop: Float = 1.45

    mutating func reset() { self = Self() }

    static func clockwise(_ a: SIMD2<Float>, _ b: SIMD2<Float>, minSpan:Float) -> Float? {
        guard simd_length(a) > minSpan, simd_length(b) > minSpan else { return nil }
        let turn = atan2(a.y*b.x - a.x*b.y, simd_dot(a,b))
        guard turn.isFinite else { return nil }
        return turn
    }
    private static func roll(_ a:WheelHand, _ b:WheelHand) -> Float? {
        // Ignore a nearly edge-on axis; using its angle can invert the wheel.
        let k = clockwise(a.knuckles,b.knuckles,minSpan:0.027)
        let p = clockwise(a.palmAxis,b.palmAxis,minSpan:0.043)
        switch (k,p) {
        case let (x?,y?) where abs(x-y) < 0.47: return x * 0.58 + y * 0.42
        case let (x?,_): return x
        default: return p
        }
    }
    private static func one(_ a:WheelHand, _ b:WheelHand, side: Float) -> Float {
        let d = b.position-a.position
        let arc = SIMD2<Float>(side*0.145, 0)
        let reach = arc + d
        // Real circular motion has priority. A straight vertical displacement
        // is also usable when there is no physical rim to support the hand.
        let rad = simd_length(reach)
        let path = clockwise(arc,reach,minSpan:0.047) ?? 0
        let vertical = -side * d.y / 0.146
        let radial = max(0,min(1,1-abs(rad-0.145)/0.110))
        let sweep = vertical + (path-vertical)*radial
        let wrist = roll(a,b) ?? 0
        if abs(wrist) > 2.25 { return sweep }
        // For a roll in place use the wrist; for an arc, use its trajectory.
        // Never add wrist rotation a second time to the turn of the hand.
        if wrist*sweep >= 0 {
            return abs(wrist) > abs(sweep) ? wrist : sweep
        }
        // A flexing wrist sometimes rolls slightly against a large physical arc.
        let confidence = min(1,max(0,(abs(sweep)-0.028)/0.115))
        return wrist + (sweep-wrist)*confidence
    }

    @discardableResult
    mutating func update(left:WheelHand?,right:WheelHand?,at now:Double) -> Float {
        guard now.isFinite else {reset();return 0}
        if let last, now < last || now-last > 0.52 {reset()}
        let dt = min(0.08, max(0, Float(now - (last ?? (now - 1.0/90.0)))))
        last = now
        let l = left?.usable == true ? left : nil
        let r = right?.usable == true ? right : nil
        let mode = (l == nil ? 0 : 1) | (r == nil ? 0 : 2)
        if mode != hands {
            hands = mode
            leftBase = l; rightBase = r
            initial = radians
        }
        var move:Float = 0
        if let l, let r, let a = leftBase, let b = rightBase {
            let v = r.position - l.position
            move = Self.clockwise(b.position-a.position, v, minSpan:0.075)
                ?? (Self.one(a,l,side:-1) + Self.one(b,r,side:1))*0.5
        } else if let r, let a = rightBase {
            move = Self.one(a,r,side:1)
        } else if let l, let a = leftBase {
            move = Self.one(a,l,side:-1)
        }
        // Four millimetres of motor noise at the rim should not move the car.
        let quiet:Float = 0.024
        let filtered = (move < 0 ? -1:1) * max(0,abs(move) - quiet)
        let target = mode == 0 ? 0 : max(-Self.stop,min(Self.stop,initial + filtered))
        let alpha = 1 - exp(-dt * (mode == 0 ? 9 : 31))
        radians += (target - radians) * alpha
        if abs(radians) < 0.0005 { radians = 0 }
        return radians
    }
}

/// One independent trace per hand. Height is measured on gravity, so nodding
/// cannot close the visor. No hand has to enter the camera blind spot at the brow.
struct VisorStroke {
    private var high: SIMD3<Float>?
    private var start = -1.0
    private var last = -1.0
    private var count = 0
    private var prev: SIMD3<Float>?
    private(set) var fraction: Float = 0
    private(set) var locked = false

    mutating func reset() { self = Self() }
    func visible(at now: Double) -> Float {
        if locked { return 1 }
        guard now >= last && now-last < 0.16 else { return 0 }
        return fraction
    }

    mutating func sample(_ point: SIMD3<Float>?, relaxed: Bool, at now: Double) {
        guard !locked else {return}
        guard now.isFinite, relaxed, let p = point, p.x.isFinite, p.y.isFinite, p.z.isFinite else {
            if !now.isFinite || now-last > 0.12 { reset() }
            return
        }
        func newTrace(_ p: SIMD3<Float>, _ now: Double) -> Self {
            var fresh = Self()
            fresh.high = p; fresh.prev = p; fresh.start = now; fresh.last = now; fresh.count = 1
            return fresh
        }
        guard let top = high, now > last, now-last <= 0.16, now-start <= 1.40,
              let prev, simd_distance(p,prev) < max(0.080,Float(now-last)*3.1) else {
            self = newTrace(p, now)
            return
        }
        let drop = top.y - p.y
        let sideways = simd_length(SIMD2<Float>(p.x-top.x, p.z-top.z))
        if drop < 0 || sideways > max(0.103, 1.7*drop) {
            self = newTrace(p, now)
            return
        }
        if drop < 0.008 { start = now; count = 1 }
        self.prev = p
        last = now
        count += 1
        fraction = max(0,min(0.96,(drop-0.013) / 0.09))
        if count >= 3 && now-start >= 0.042 && drop >= 0.090 && sideways <= drop * 1.5 {
            fraction = 1
            locked = true
        }
    }
}

/// Hysteresis on independent fingers rather than thumb contact. A real release
/// wins immediately over tracking grace. Missing data expires on a time limit.
struct GraspLatch {
    private var candidate: Double?
    private var observed: Double?
    private var closed = false
    private(set) var amount: Float = 0
    static let grace: Double = 0.115

    mutating func reset() { self = Self() }
    func held(at t: Double) -> Bool {
        guard let observed, t >= observed, t-observed <= Self.grace else { return false }
        return closed
    }

    mutating func update(_ strength:Float?, at t:Double, confirmAfterStall:Bool=false) {
        // No extrapolation while samples are missing. Only a *new* strong
        // reading can resume an existing held grip after a renderer stall.
        if let observed, t < observed || t-observed > Self.grace {
            let resume=confirmAfterStall && t>observed && t-observed<=0.52 &&
                       closed && (strength ?? 0)>=0.66
            reset()
            if resume {closed=true}
        }
        guard t.isFinite, let strength, strength.isFinite else {
            if !t.isFinite { reset() }
            return
        }
        observed = t
        amount = min(1,max(0,strength))
        if amount < 0.39 { closed = false; candidate = nil; return }
        if !closed {
            if amount >= 0.61 {
                let since = candidate ?? t
                candidate = since
                if t-since >= 0.042 { closed = true }
            } else if amount < 0.54 { candidate = nil }
        }
    }
}
