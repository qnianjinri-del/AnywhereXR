import Foundation
import simd

/// Only the midpoint and aperture of a thumb–index contact survive a hand update.
/// A fresh open sample is required after tracking loss, a pause or a menu action.
struct ContactPoint {
    private var previous = -1.0
    private var armed = false
    private var began: Double?
    private(set) var start = XYZ.zero
    private(set) var position = XYZ.zero
    mutating func sample(at t: Double, gap: Float?, point p: XYZ?) {
        guard let gap, let p, gap.isFinite, gap >= 0, t.isFinite, finite3(p) else {
            self = ContactPoint(); return
        }
        if previous >= 0 && (t < previous || t-previous>0.134 || simd_distance(p,position)>0.161) {
            self = ContactPoint()
        }
        previous=t; position=p
        if gap>=0.032 { began=nil; armed=true }
        else if gap<0.021 && armed && began==nil { start=p; began=t }
    }
    func down(at t: Double) -> Bool {
        began != nil && previous <= t && t-previous<=0.134
    }
    func age(at t: Double) -> Double { t-(began ?? t) }
}

/// One and only one input owner per frame. A two-hand hold immediately suspends
/// walking. A lateral span is measured in the head frame at the *start* of the
/// gesture so looking around or lifting both hands cannot run the clock.
struct GardenHands {
    enum Action {
        case free, block, release
        case lift(Float), spread(Float)
        case inspect(XYZ)
    }
    private enum Lock {
        case none, waiting, seating
        case lift(Bool,XYZ,Float)
        case pair(XYZ,Float,Float)
        case examine(Bool,simd_quatf)
    }
    private var lock = Lock.none
    private var left = ContactPoint(), right = ContactPoint()
    mutating func reset() { self = GardenHands() }
    mutating func update(rightHand: Bool, gap: Float?, at t: Double, point: XYZ?) {
        if rightHand { right.sample(at:t,gap:gap,point:point) }
        else { left.sample(at:t,gap:gap,point:point) }
    }
    /// Allow time for the other hand to join before a single pinch can walk.
    /// This never disarms the independent hold recognizer.
    func preparing(_ time:Double) -> Bool {
        (left.down(at:time) && left.age(at:time)<0.47) ||
        (right.down(at:time) && right.age(at:time)<0.47)
    }
    mutating func read(_ t: Double, yaw: simd_quatf, story: Restoration, inspect: Bool) -> Action {
        let l=left.down(at:t), r=right.down(at:t)
        func halt() -> Lock { (l || r) ? .waiting : .none }
        // A visitor can keep the lifting hand pinched and add the other.
        // Take the baseline only once the first block is fully seated.
        func takeSpan() -> Lock {
            let axis=yaw.act(XYZ(1,0,0))
            let span=simd_dot(right.position-left.position,axis)
            if story.canSpread && span > 0.055 && span < 1.05 {
                return .pair(axis,span,story.target)
            }
            if story.lift<1 && story.liftTarget==1 { return .seating }
            return .waiting
        }
        switch lock {
        case .seating:
            guard l && r else { lock=halt(); return .release }
            if story.canSpread { lock=takeSpan() }
            return .block
        case .waiting:
            if !l && !r { lock = .none }
            return .block
        case .pair(let axis,let anchor,let initial):
            guard l && r && story.canSpread else { lock=halt(); return .release }
            let span = simd_dot(right.position-left.position,axis)
            guard span.isFinite && span>=0.045 else { lock = .waiting; return .release }
            let delta=span-anchor
            // A small dead band rejects tremor. About sixteen centimetres per hand
            // is a full sweep. Several smaller pulls can cover the same distance.
            let linear=max(0,delta-0.012)/0.324
            return .spread(sat(initial+linear))
        case .lift(let rightSide,let away,let initial):
            guard rightSide ? r : l else { lock=halt(); return .release }
            if l && r {
                if story.liftTarget==1 { lock=takeSpan();return .block }
                lock = .waiting; return .release
            }
            let palm = rightSide ? right : left, delta = palm.position-palm.start
            return .lift(sat(initial + (delta.y+simd_dot(delta,away)*0.38-0.012)/0.151))
        case .examine(let rightSide,let orientation):
            guard (rightSide ? r : l) && !(l && r) else { lock=halt(); return .release }
            let d = rightSide ? right : left
            return .inspect(orientation.inverse.act(d.position-d.start))
        case .none: break
        }
        if l && r { lock=takeSpan(); return .block }
        if l || r {
            let h = r ? right : left
            if story.canLift {
                let v=h.position-h.start, away=yaw.act(XYZ(0,0,-1))
                let rise = v.y+simd_dot(v,away)*0.38
                if rise>0.028 && v.y>0.014 && h.age(at:t)<1.45 {
                    lock = .lift(r,away,story.liftTarget)
                    return .lift(sat(story.liftTarget+(rise-0.012)/0.151))
                }
            } else if story.finished && inspect && h.age(at:t)>0.155 {
                lock = .examine(r,yaw)
                return .inspect(yaw.inverse.act(h.position-h.start))
            }
        }
        return .free
    }
}
