import Foundation
import simd

/// A continuous contact, independent of the double-tap recognizer.
/// Require an open hand before a new hold. A short pinch can still operate the controls.
struct Press {
    private var since: Double?
    private var sample: Double?
    private var armed = false
    private static let stale = 0.112
    mutating func cancel() { self = Press() }
    mutating func update(_ gap: Float?, at now: Double) {
        guard let gap, gap.isFinite, gap >= 0, now.isFinite else { cancel(); return }
        if let prev=sample, now<prev || now-prev > Self.stale { cancel() }
        sample = now
        if gap >= 0.031 { since = nil; armed = true; return }
        if since == nil && gap < 0.021 && armed { since = now }
    }
    func held(at now: Double) -> Bool {
        guard let since, let sample, now >= sample, now-sample <= Self.stale else { return false }
        return now-since >= 0.225
    }
}

/// Integrate metres per second independently of the update rate. No inertia on release,
/// artificial turn, vertical movement, camera bob or accumulated jump after a stalled frame.
struct WalkDrive {
    private var moving: Float = 0
    private(set) var speed: Float = 0
    mutating func stop() { moving=0; speed=0 }
    mutating func integrate(held: Bool, dt: Float, reduced: Bool) -> Float {
        guard held, dt.isFinite, dt > 0, dt < 0.115 else { stop(); return 0 }
        let d = min(0.06,dt)
        moving = min(moving+d,3)
        let limit: Float = reduced ? 0.62 : 1.29
        let target = limit*(0.19+0.81*smooth(0.0,reduced ? 0.77 : 0.52,moving))
        let result = d*(speed+target)*0.5
        speed = target
        return result
    }
}

/// Signed clearance field sampled from the garden's actual steps, trees, walls and basins.
/// Only constrains the virtual stroll. This program does not map a user's room.
struct Promenade {
    private let w: Int, h: Int
    private let x0: Float, z0: Float, pitch: Float
    private let distance: [Int16]
    init(_ url: URL) throws {
        let data = try Data(contentsOf:url)
        let fault = StageFault.art("Paths.grid")
        guard data.count >= 24 else { throw fault }
        let header = data.withUnsafeBytes { src in (0..<6).map { src.loadUnaligned(fromByteOffset:4*$0,as:UInt32.self) } }
        w = Int(header[1]); h = Int(header[2])
        x0 = Float(bitPattern:header[3]); z0 = Float(bitPattern:header[4]); pitch = Float(bitPattern:header[5])
        guard header[0]==0x4b4c4157, (16...4096).contains(w), (16...4096).contains(h), x0.isFinite, z0.isFinite, (0.01...0.12).contains(pitch),
              data.count==24+2*w*h else { throw fault }
        let n = w*h
        distance = data.withUnsafeBytes { raw in
            Array(UnsafeBufferPointer(start:raw.baseAddress!.advanced(by:24).assumingMemoryBound(to:Int16.self),count:n))
        }
    }
    func room(_ p: XYZ) -> Float {
        let a = (p.x-x0)/pitch, b = (p.z-z0)/pitch
        guard a>=0, b>=0, a<Float(w-1), b<Float(h-1) else { return -100 }
        let i = Int(a), j = Int(b)
        let u = a-Float(i), v = b-Float(j)
        let at = i+j*w
        let t = Float(distance[at])*(1-u)+Float(distance[at+1])*u
        let s = Float(distance[at+w])*(1-u)+Float(distance[at+1+w])*u
        return (t*(1-v)+s*v)/64
    }
    func permitted(at p: XYZ, heading: XYZ, step: Float) -> XYZ {
        guard step > 0, step <= 0.10, finite3(heading), finite3(p) else { return .zero }
        let margin: Float = 0.54
        let straight = unit(XYZ(heading.x,0,heading.z),fallback:.zero)
        let start = room(p)
        let proposed = p + straight*step
        if room(proposed) >= min(start+0.0002,margin) { return straight*step }
        guard start > margin-0.043 else { return .zero }
        // At a glancing angle follow the lip of a pool. Looking directly at it stops there.
        let dx=XYZ(0.09,0,0), dz=XYZ(0,0,0.09)
        let g = unit(XYZ(room(p+dx)-room(p-dx),0,room(p+dz)-room(p-dz)),fallback:.zero)
        let along = straight - simd_dot(straight,g)*g
        if simd_length_squared(along)<0.10 { return .zero }
        let slide = step*along
        return room(p+slide) >= margin-0.003 ? slide : .zero
    }
}

extension WaterDoor {
    func translated(by offset: XYZ) -> WaterDoor {
        var result = self
        result.base.foot += offset
        result.center += offset
        return result
    }
    /// Detect an explicit virtual stride on its own frame. The physical tracker
    /// can lose its lead-in if a visitor rests close to the opening before moving again.
    func stride(at eye: XYZ, forward: XYZ, distance: Float) -> (door: WaterDoor, offset: XYZ, enters: Bool)? {
        guard distance > 0, distance <= 0.10, finite3(eye), finite3(forward),
              let normal=approach(eye,forward:forward) else { return nil }
        let offset = -normal*distance
        let next=translated(by:offset)
        // Never treat a pause, a tracking sample on its own, or an off-axis step as entry.
        let q=next.local(eye)
        return (next,offset,q.z <= 0 && next.containsEye(q))
    }
    func approach(_ eye: XYZ, forward: XYZ) -> XYZ? {
        let q=local(eye)
        guard q.z > -0.16, containsEye(q), simd_dot(forward,base.yaw.act(XYZ(0,0,-1))) > 0.56 else { return nil }
        // Approach along the stable doorway normal. Small head rotations won't miss the opening.
        return base.yaw.act(XYZ(0,0,-1))
    }
}
