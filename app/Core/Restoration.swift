import Foundation
import simd

/// The clock can advance only after the rider at the west jamb is home.
/// Architecture, pigment and flowing water have separate, ordered boundaries.
struct Restoration {
    enum Beat: Int { case fallen, latched, assembling, returningColor, fountain }
    private(set) var lift: Float = 0
    private(set) var liftTarget: Float = 0
    private(set) var fraction: Float = 0
    private(set) var target: Float = 0
    private(set) var pigment: Float = 0
    private var automatic = false
    private var sinceLatch: Float = 0
    private var wash: Float = 0
    var canLift: Bool { lift<1 && liftTarget<1 }
    var canSpread: Bool { lift>=1 && fraction<1 && !automatic && target<1 }
    var finished: Bool { pigment>=1 }
    var moving: Bool { automatic || lift != liftTarget || fraction != target }
    var beat: Beat {
        if finished { return .fountain }
        if fraction>=1 { return .returningColor }
        if lift<1 { return .fallen }
        if fraction>0 || target>0 { return .assembling }
        return .latched
    }
    var bloom: Float { smooth(0,0.15,sinceLatch)*(1-smooth(0.16,0.86,sinceLatch)) }
    var mineral: Float { smooth(0.22,0.97,fraction) }
    var colorClock: Float { wash }
    var currentFrame: Float { 142+112*fraction }
    mutating func liftByHand(_ amount: Float) {
        guard canLift, amount.isFinite else { return }
        liftTarget = amount >= 0.886 ? 1 : sat(amount)
    }
    mutating func sweep(_ amount: Float) {
        guard canSpread, amount.isFinite else { return }
        // The outward stroke only restores. Bringing the hands closer to
        // regrip or a brief tremor cannot pull already placed blocks away.
        target = amount>0.94 ? 1 : max(target,sat(amount))
    }
    mutating func drop() {
        if canLift {
            if liftTarget>0.71 { liftTarget=1 }
            else if liftTarget<0.045 { liftTarget=0 }
        }
        if target<1 && target>0 && !automatic {
            // If the fingers release midway, stop right there. Ignore a few
            // millimetres of lag, never continue to the end without a full pull.
            target=min(target,fraction+0.017)
        }
    }
    mutating func alternate() {
        if canLift { automatic=true; liftTarget=1 }
        else if canSpread { automatic=true; target=1 }
    }
    mutating func stopAuto() {
        if automatic {
            liftTarget=lift; target=fraction; automatic=false
        }
    }
    mutating func advance(_ raw: Float, reduced: Bool) {
        let dt=min(max(raw,0),0.084)
        guard dt>0 else { return }
        func chase(_ x: Float,_ y: Float,_ rate: Float) -> Float {
            let d=y-x
            let s=min(abs(d),min(dt*rate,abs(d)*(1-exp(-dt*19))+0.026*dt))
            return abs(d)<0.0009 ? y : x+copysign(s,d)
        }
        if lift<1 {
            let speed: Float = reduced ? 0.48 : (automatic ? 0.69 : 1.61)
            lift=chase(lift,liftTarget,speed)
            if lift>=0.999 && liftTarget==1 { lift=1; automatic=false }
            return
        }
        sinceLatch += dt
        if fraction<1 {
            // Bound the speed of the masonry even on a very fast arm movement.
            let speed: Float = reduced ? 0.125 : (automatic ? 0.202 : 0.366)
            fraction=chase(fraction,target,speed)
            if fraction>=0.999 && target==1 { fraction=1; automatic=false }
            return
        }
        wash = min(1,wash+dt/(reduced ? 1.64 : 1.12))
        pigment=smooth(0.092,1.0,wash)
    }
}

/// After the fountain returns, the visitor can still take the *same* stone
/// from its socket for a close look. This does not start another time cycle.
struct Study {
    private(set) var withdrawn: Float = 0
    private(set) var apart = false
    private(set) var held = false
    private var offset = XYZ.zero
    private var saved = XYZ.zero
    private var goal = XYZ.zero
    private var yaw: Float = 0
    private var initialYaw: Float = 0
    private var targetYaw: Float = 0
    private var tilt: Float = 0
    private var dragStart = false
    private var returnPlane: Float?
    private var moveDistance: Float = 0
    mutating func recover() {
        held=false; apart=false
    }
    mutating func toggle() {
        held=false; apart.toggle()
        if apart { offset = .zero; goal = .zero; targetYaw = 0; yaw=0 }
    }
    mutating func drag(_ delta: XYZ) {
        guard finite3(delta) else { return }
        if !held {
            if !apart { toggle() }
            held=true; saved=goal; initialYaw=targetYaw
            dragStart = withdrawn>0.94
            returnPlane = dragStart ? 0:nil
            moveDistance=0
        }
        moveDistance=max(moveDistance,simd_length(delta))
        goal=simd_clamp(saved + delta * XYZ(4.68,4.2,3.75),
                        XYZ(-2.3,-0.79,-0.31),XYZ(0.37,0.66,0.47))
        targetYaw=initialYaw+min(3.62,max(-3.62,-delta.x*13.8))
        // The second pinch need not be a separate gesture. A new push is
        // measured relative to the moment the piece reaches the visitor.
        if withdrawn>0.94 && apart {
            if returnPlane == nil { returnPlane=delta.z }
            if let z=returnPlane, delta.z < z-0.096 { apart=false }
        }
    }
    mutating func end() {
        if held && dragStart && moveDistance<0.014 { recover() }
        held=false
    }
    mutating func update(_ dt: Float,reduced: Bool) {
        let n=dt*(reduced ? 0.64 : 0.89)
        withdrawn=sat(withdrawn+(apart ? n : -n))
        let gain=1-exp(-dt*14)
        offset+=(goal-offset)*gain
        yaw+=(targetYaw-yaw)*gain
        tilt+=(-offset.y*0.34-tilt)*gain
        if withdrawn==0 && !apart && !held { self = Study() }
    }
    func pose(path: StoneRoute) -> AirPose {
        guard withdrawn>0 else { return AirPose(path.home) }
        // Follow the film's last eleven frames exactly in reverse. Leave a
        // clear sightline to the real gap by hovering off the camera axis.
        let rail=path.at(144-11.5*smooth(0,0.59,withdrawn))
        let turn=Vantage.pier.bearing.inverse
        let q=turn * simd_quatf(angle:yaw-0.722,axis:up) * simd_quatf(angle:tilt+0.052,axis:XYZ(1,0,0))
        let eye=Vantage.pier.eye+up*1.62
        let aim=eye+turn.act(XYZ(1.19,-0.067,-2.61)+offset)
        return rail.toward(AirPose(aim,q),smooth(0.30,1,withdrawn))
    }
}
