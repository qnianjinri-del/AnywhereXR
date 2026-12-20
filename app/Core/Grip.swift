import Foundation
import simd

/// Four finger chains in metres. No images or hand data are written to disk.
struct DigitArc {
    let base: XYZ?
    let pip: XYZ?
    let dip: XYZ?
    let tip: XYZ?
    /// Bend at the MCP and PIP plus how far the end has folded back toward the palm.
    /// The thumb is deliberately excluded. It is often hidden by a closed hand.
    func flex(_ wrist: XYZ) -> Float? {
        guard let a=base, let b=pip, let c=dip ?? tip,
              finite3(wrist),finite3(a),finite3(b),finite3(c) else { return nil }
        let metacarpal=simd_distance(a,wrist)
        guard (0.033...0.16).contains(metacarpal),
              (0.008...0.095).contains(simd_distance(a,b)),
              (0.006...0.095).contains(simd_distance(b,c)) else { return nil }
        let forward=unit(a-wrist)
        let first=unit(b-a)
        let second=unit(c-b)
        let mcp=smooth(0.90,0.13,simd_dot(forward,first))
        let pipBend=smooth(0.89,0.15,simd_dot(first,second))
        let end: XYZ
        if let p=tip, finite3(p), simd_distance(p,c)<0.058 { end=p }
        else { end=c }
        let returnToPalm=smooth(0.52,0.02,simd_dot(end-a,forward)/metacarpal)
        return 0.32*mcp + 0.37*pipBend + 0.31*returnToPalm
    }
}

struct HandShape {
    let arcs:[DigitArc] // index, middle, ring, little
    let wrist:XYZ
    let palm:XYZ
    var curl: Float? {
        guard arcs.count == 4, finite3(palm) else { return nil }
        let flex=arcs.map { $0.flex(wrist) }
        let scores=flex.compactMap { $0 }.sorted()
        // Index plus two others, or all three non-index fingers if the index
        // is hidden. A pointing hand has a visible straight index and fails.
        guard scores.count>=3 else { return nil }
        if let index=flex[0],index<0.36 { return min(index,scores[0]) }
        let strong=scores.suffix(3).reduce(Float.zero,+)/3
        let lower=scores[scores.count-3]
        return sat(strong*0.55 + lower*0.45)
    }
    var shape: PalmShape? {
        guard arcs.count == 4 else {return nil}
        func chain(_ digit: DigitArc) -> DigitChain? {
            guard let a=digit.base,let b=digit.pip,let c=digit.dip,let d=digit.tip else {return nil}
            return DigitChain(a,b,c,d)
        }
        guard let i=chain(arcs[0]),let m=chain(arcs[1]),let r=chain(arcs[2]),let l=chain(arcs[3]) else {return nil}
        return PalmShape(wrist:wrist,index:i,middle:m,ring:r,little:l)
    }
    func gripPose(x:XYZ,y:XYZ)->WheelHand {
        func project(_ v:XYZ)->SIMD2<Float> { SIMD2(simd_dot(v,x),simd_dot(v,y)) }
        let row:XYZ
        if arcs.count==4, let a=arcs[0].base,let b=arcs[3].base {row=a-b}
        else {row = .zero}
        let m = arcs.count==4 ? (arcs[1].base ?? palm) : palm
        return WheelHand(project(palm),project(row),project(m-wrist))
    }
}

struct GripFilter {
    private var last: Double?
    private var latch = GraspLatch()
    private var foldedSince: Double?
    private(set) var armed=false
    private(set) var value:Float=0
    private(set) var pose:HandShape?
    var palm:XYZ { pose?.palm ?? .zero }
    var closed:Bool { last.map { latch.held(at:$0) } ?? false }
    mutating func reset() { self=GripFilter() }
    mutating func update(_ shape:HandShape?, at t:Double, allowStart:Bool=false, strength:Float?=nil) {
        guard let shape, t.isFinite, finite3(shape.palm) else { reset(); return }
        // A missing hand is never allowed to operate the car. With a valid
        // palm a single occluded sample cannot re-arm or extend a grasp.
        guard let raw=strength ?? shape.shape?.grip ?? shape.curl else {
            if let last,t>=last,t-last<=0.075 {return}
            reset();return
        }
        if let last, t < last || t-last>0.52 { reset() }
        last=t;pose=shape
        if raw < 0.47 { armed=true }
        if raw < 0.65 { foldedSince=nil }
        if !armed && allowStart && raw>=0.65 {
            // A visitor may already be closing their fingers when the wheel
            // loads. Require sustained intent, never a single closed frame.
            if foldedSince == nil { foldedSince=t }
            if t-(foldedSince ?? t) >= 0.225 {armed=true}
        }
        latch.update(armed ? raw:0,at:t,confirmAfterStall:armed)
        value=armed ? smooth(0.24,0.76,raw) : 0
    }
    func current(_ t:Double) -> Bool {
        guard let last else {return false}
        return t>=last && t-last<=GraspLatch.grace
    }
    func isClosed(_ t:Double) -> Bool { current(t) && latch.held(at:t) }
}

/// Check reach in the tracked head's frame, measure downward travel in the
/// gravity-aligned world frame. A nod or a change of chair height is not a swipe.
struct VisorSweep {
    private var stroke=VisorStroke()
    mutating func reset(){stroke.reset()}
    func progress(at now:Double)->Float {stroke.visible(at:now)}
    mutating func update(_ hand:XYZ?,open:Bool,at t:Double,world:XYZ?=nil) -> Bool {
        guard let h=hand, finite3(h), abs(h.x)<0.505,h.z < -0.105,h.z > -0.94,(-0.68...0.48).contains(h.y) else {
            stroke.sample(nil,relaxed:false,at:t);return false
        }
        let before = stroke.locked
        stroke.sample(world ?? h,relaxed:open,at:t)
        return !before && stroke.locked
    }
}

struct PitHands {
    private(set) var l=GripFilter(),r=GripFilter()
    private var leftSweep=VisorSweep(), rightSweep=VisorSweep()
    private var rim = DirectWheel()
    private(set) var swept:Double?
    mutating func reset() { self=PitHands() }
    mutating func update(right:Bool, sample:HandShape?, time:Double, relative:XYZ?, readingVisor:Bool,
                         allowStart:Bool=false, geometry:PalmShape?=nil) {
        let shape = geometry ?? sample?.shape
        if right { r.update(sample,at:time,allowStart:allowStart,strength:shape?.grip) }
        else { l.update(sample,at:time,allowStart:allowStart,strength:shape?.grip) }
        guard readingVisor else {
            if right {rightSweep.reset()} else {leftSweep.reset()}
            return
        }
        let open = shape.map { $0.openness >= 0.48 } ?? ((sample?.curl ?? 1)<0.48)
        let trigger = right ? rightSweep.update(relative,open:open,at:time,world:sample?.palm)
                            : leftSweep.update(relative,open:open,at:time,world:sample?.palm)
        if trigger { swept=time }
    }
    func visor(at t:Double)->Float {
        max(leftSweep.progress(at:t),rightSweep.progress(at:t))
    }
    func hasSweep(_ t:Double)->Bool {
        guard let swept else { return false }
        return swept<=t && t-swept<0.56
    }
    func grip(_ t:Double)->Bool { l.isClosed(t) || r.isClosed(t) }
    func engagement(_ t:Double)->Float {
        max(l.current(t) ? l.value:0, r.current(t) ? r.value:0)
    }
    mutating func steering(_ t:Double, rightAxis:XYZ, upAxis:XYZ, enabled:Bool)->Float? {
        guard enabled else { rim.reset(); return nil }
        let left = l.isClosed(t) ? l.pose?.gripPose(x:rightAxis,y:upAxis) : nil
        let right = r.isClosed(t) ? r.pose?.gripPose(x:rightAxis,y:upAxis) : nil
        return rim.update(left:left,right:right,at:t)
    }
}
