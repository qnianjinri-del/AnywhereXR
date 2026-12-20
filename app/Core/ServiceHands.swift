import Foundation
import simd

/// Both hands must initiate real pinches, then travel outwards along the
/// original head frame. A single pinch turns the isolated V6 only on its stand.
/// Everywhere else it remains the familiar forward transit gesture.
struct ServiceHands {
    enum Mode { case off,spread,stand,display,detail }
    struct Result {
        var busy=false,open=false
    }
    private var a=ContactPoint(),b=ContactPoint()
    private var previous=Mode.off
    private var basis=XYZ(1,0,0),startA=XYZ.zero,startB=XYZ.zero
    private var pairing=false
    private var right:Bool?
    private var offset:Float=0
    private(set) var angle:Float=0
    private var target:Float=0
    // In part inspection the two-point gesture is reversible. The current
    // value is latched on release, on hand loss, and when a menu opens.
    private(set) var tilt:Float=0
    private(set) var opening:Float=0
    private var elevation:Float=0,turnUp:Float=0,spreadStart:Float=0,travel:Float=0
    private var clutch=false,buttonActive=false
    mutating func restDetail(open:Float=0) {
        release()
        opening=sat(open);travel=opening;buttonActive=false;previous = .detail
        target=0;angle=0;tilt=0;turnUp=0
    }
    mutating func detailButton(_ value:Float) {
        release()
        travel=sat(value);buttonActive=true
    }
    mutating func sample(right:Bool,gap:Float?,point:XYZ?,at now:Double) {
        if right {b.sample(at:now,gap:gap,point:point)}
        else {a.sample(at:now,gap:gap,point:point)}
    }
    mutating func release() {
        a=ContactPoint();b=ContactPoint()
        right=nil;pairing=false;target=angle;turnUp=tilt;clutch=false;if !buttonActive {travel=opening}
    }
    mutating func evaluate(_ mode:Mode,at now:Double,dt:Float,horizontal:XYZ,enabled:Bool)->Result {
        if mode != previous {release();previous=mode}
        if mode != .stand && mode != .display && mode != .detail {angle=0;target=0}
        guard finite3(horizontal),now.isFinite,dt.isFinite else {release();return .init()}
        if mode == .detail && buttonActive {
            opening+=max(-0.061,min(0.061,(travel-opening)*(1-exp(-6*max(0,min(0.06,dt))))))
            if abs(opening-travel)<0.0007 {opening=travel;buttonActive=false}
        }
        guard enabled else {release();return .init()}
        let left=a.down(at:now),other=b.down(at:now)
        let both = mode == .display && left && other
        if both {right=nil;target=angle}
        switch both ? Mode.spread : mode {
        case .off:return Result()
        case .spread:
            guard left && other else {pairing=false;return Result()}
            if !pairing {
                basis=unit(horizontal,fallback:XYZ(1,0,0))
                startA=a.position;startB=b.position
                pairing=true
            }
            let moveA=simd_dot(startA-a.position,basis)
            let moveB=simd_dot(b.position-startB,basis)
            let gap=simd_dot(b.position-a.position,basis)
            let open=min(a.age(at:now),b.age(at:now))>0.133 && min(moveA,moveB)>0.044 &&
                     moveA+moveB>0.173 && gap>0.267 && gap<0.93
            return Result(busy:true,open:open)
        case .stand,.display,.detail:
            let fine=mode == .detail
            var owned=false
            if fine {
                if left && other {
                    if !clutch {
                        basis=unit(horizontal,fallback:XYZ(1,0,0))
                        startA=a.position;startB=b.position
                        spreadStart=opening;clutch=true;buttonActive=false
                        right=nil;target=angle;turnUp=tilt
                    }
                    let diff=simd_dot((b.position-startB)-(a.position-startA),basis)
                    let change=max(0,abs(diff)-0.009)*(diff<0 ? -1:1)
                    travel=sat(spreadStart+change/0.267)
                    owned=true
                } else {clutch=false}
                if !buttonActive {opening+=max(-0.079,min(0.079,(travel-opening)*(1-exp(-13*max(0,min(0.06,dt))))))
                if abs(opening-travel)<0.0007 {opening=travel}}
            }
            pairing=false
            if let r=right, r ? !other:!left {right=nil}
            if !owned && right==nil && (left || other) {
                basis=unit(horizontal,fallback:XYZ(1,0,0))
                right=other
                startA=other ? b.position:a.position
                offset=angle;elevation=tilt
            }
            if let right {
                let u=simd_dot((right ? b.position:a.position)-startA,basis)
                let dx=max(0,abs(u)-0.004)*(u<0 ? -1:1)
                target=offset+dx*8.45
                if fine {
                    let dy=(right ? b.position.y:a.position.y)-startA.y
                    turnUp=max(-1.42,min(1.42,elevation-dy*6.3))
                    tilt+=max(-0.088,min(0.088,(turnUp-tilt)*(1-exp(-16*max(0,min(0.06,dt))))))
                }
            }
            angle+=max(-0.113,min(0.113,(target-angle)*(1-exp(-17*max(0,min(0.06,dt))))))
            if abs(angle)>2*Float.pi {
                let d=2*Float.pi*(angle<0 ? -1:1)
                angle-=d;offset-=d;target-=d
            }
            return Result(busy:true,open:false)
        }
    }
}
