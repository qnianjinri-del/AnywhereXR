import Foundation
import simd

typealias XYZ = SIMD3<Float>
let up = XYZ(0, 1, 0)
let tau = Float.pi * 2

@inlinable func unit(_ v: SIMD3<Float>, fallback: SIMD3<Float> = SIMD3(0, 0, 1)) -> SIMD3<Float> {
    let n = simd_length_squared(v)
    return n > 1e-10 ? v * (1 / sqrt(n)) : fallback
}
@inlinable func sat(_ v: Float) -> Float { min(max(v, 0), 1) }
@inlinable func smooth(_ a: Float, _ b: Float, _ v: Float) -> Float {
    let u = sat((v - a)/(b - a))
    return u*u*(3 - 2*u)
}
@inlinable func finite3(_ p: SIMD3<Float>) -> Bool { p.x.isFinite && p.y.isFinite && p.z.isFinite }
extension simd_float4x4 {
    var point: XYZ { XYZ(columns.3.x, columns.3.y, columns.3.z) }
    var sight: XYZ { -XYZ(columns.2.x, columns.2.y, columns.2.z) }
}

/// Two contacts of the *same* hand separated by a definite release. Measurements in metres.
struct PinchPair {
    private var down = false
    private var first: Double?
    private var previous: Double?
    private var waitForOpen = true
    private var blockedUntil = -1.0
    private var lastGap: Float = 1
    private var startDistance: Float = 0
    var primed: Bool { first != nil }
    func waitingForSecond(at now: Double) -> Bool {
        guard let t = first, let prev = previous else { return false }
        return now >= t && now - t <= 0.94 && now - prev < 0.24
    }
    mutating func reset() { self = PinchPair() }
    mutating func update(gap: Float?, at now: Double) -> Bool {
        guard now.isFinite else { reset(); return false }
        if let prev = previous {
            if now < prev { reset(); return false }
            if now - prev > 0.24 { down = false; first = nil; waitForOpen = true; startDistance = 0 }
        }
        if let mark = first, now - mark > 0.94 { first = nil }
        guard let d = gap, d >= 0, d.isFinite else { return false }
        previous = now
        defer { lastGap = d }
        // A second squeeze needs an actual reopening, never just a noisy gap sample.
        if d >= 0.032 {
            down = false
            waitForOpen = false
            startDistance = max(d, startDistance)
        }
        guard now >= blockedUntil, !waitForOpen, !down, d <= 0.0265,
              startDistance - d >= 0.0075, d <= lastGap else { return false }
        down = true; startDistance = 0
        if let mark = first {
            guard now - mark >= 0.092 else { return false }
            first = nil
            blockedUntil = now + 0.58
            waitForOpen = true
            return true
        }
        first = now
        return false
    }
}

/// Flat tracking frame. Local +Z faces the visitor and local Y is gravity-aligned.
struct ViewBase {
    var foot: XYZ
    var yaw: simd_quatf
    var eyeHeight: Float
    init(eye: XYZ, look: XYZ) {
        let z = unit(XYZ(-look.x, 0, -look.z))
        yaw = simd_quatf(angle: atan2(z.x, z.z), axis: up)
        eyeHeight = (0.7...2.23).contains(eye.y) ? eye.y : 1.57
        foot = eye - up*eyeHeight
    }
    func world(_ p: XYZ) -> XYZ { foot + yaw.act(p) }
}
struct WaterDoor {
    var base: ViewBase
    var center: XYZ
    let rx: Float
    let ry: Float
    init(base: ViewBase, distance: Float = 1.82) {
        self.base = base
        let height = min(3.03, max(2.23, base.eyeHeight+0.86))
        rx = max(0.88, height*0.364)
        ry = height*0.5
        center = base.world(XYZ(0, height*0.5 - 0.012, -distance))
    }
    func local(_ q: XYZ) -> XYZ { base.yaw.inverse.act(q - center) }
    func containsEye(_ q: XYZ) -> Bool {
        let x = q.x / (rx - 0.115), y = q.y / (ry - 0.105)
        return x*x + y*y <= 1
    }
}

/// Require an unbroken tracked path, from the front through the actual ellipse.
/// Reacquiring tracking, approaching the rim from behind or simply waiting cannot enter.
struct Threshold {
    private var prior: XYZ?
    private var time: Double?
    private var leadIn = false
    mutating func invalidate() { prior = nil; time = nil; leadIn = false }
    mutating func sample(_ p: XYZ?, at now: Double, door: WaterDoor) -> Bool {
        guard let p, finite3(p) else { invalidate(); return false }
        let q = door.local(p)
        defer { prior = q; time = now }
        guard let t = time, let last = prior, now > t, now - t < 0.21,
              simd_distance(last, q) < min(0.28, Float(now - t)*3.4 + 0.035) else {
            leadIn = q.z > 0.16
            return false
        }
        if q.z > 0.16 { leadIn = true }
        guard leadIn, last.z > 0, q.z <= 0 else { return false }
        leadIn = false
        let hit = last + (q - last)*(last.z/(last.z - q.z))
        return door.containsEye(hit)
    }
}

enum Vantage: String, CaseIterable, Identifiable {
    case axis = "中轴", deer = "临池", tower = "西塔", court = "远观", quarry = "拾石", pier = "初石"
    var id: String { rawValue }
    var fixedLookout: Bool { self == .quarry || self == .pier }
    var eye: XYZ {
        switch self {
        case .axis: return XYZ(0, 0, 17.6)
        case .deer: return XYZ(1.5, 0, 9.8)
        case .tower: return XYZ(-10.7, 0, 12.3)
        case .court: return XYZ(0, 0, 23.0)
        case .quarry: return XYZ(-8.59, 0.61, 1.16)
        case .pier: return XYZ(-5.29, 2.49, -1.11)
        }
    }
    var focus: XYZ {
        switch self {
        case .quarry: return XYZ(-4,0,-4.83)
        case .pier: return XYZ(-3.6254, 0, -6.59339)
        case .tower: return XYZ(-14.68, 0, 5.93)
        case .deer: return XYZ(0, 0, 0.6)
        default: return .zero
        }
    }
    var bearing: simd_quatf {
        let z = eye - focus
        return simd_quatf(angle: -atan2(z.x, z.z), axis: up)
    }
}
