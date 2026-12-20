import Foundation
import simd

enum PortOfCall:String,CaseIterable,Identifiable {
    case orbit="天弧", paddock="车房", garden="大水法"
    var id: String { rawValue }
    var code:String { self == .orbit ? "ARC · 07" : self == .paddock ? "RB · 01" : "Y–01" }
}
enum PitView:String,CaseIterable,Identifiable {
    case arrival="全景",axle="左前轮",hub="轮毂",profile="车侧",engine="动力舱",tail="车尾",apron="赛道口",cockpit="座舱",chase="跟车",display="转台"
    var id:String { rawValue }
    var eye:XYZ {
        switch self {
        case .arrival:return XYZ(-2.96,1.242,-5.136)
        case .axle:return XYZ(-2.976,0.855,-2.824)
        case .hub:return XYZ(-2.463,0.626,-1.934)
        case .engine:return XYZ(2.919,1.257,0.34)
        case .profile:return XYZ(-2.931,1.319,-0.833)
        case .tail:return XYZ(1.953,1.323,4.528)
        case .apron:return XYZ(-0.86,1.397,-6.27)
        case .cockpit:return XYZ(0,0.766,-0.047)
        case .chase:return XYZ(-0.295,1.625,5.435)
        case .display:return XYZ(-4.173,1.314,-4.963)
        }
    }
    var aim:XYZ {
        switch self {
        case .arrival:return XYZ(-0.136,0.569,-0.465)
        case .axle:return XYZ(-1.13,0.57,-1.64)
        case .hub:return XYZ(-1.01,0.45,-1.7)
        case .engine:return XYZ(0,0.971,1.094)
        case .profile:return XYZ(0,0.43,-0.19)
        case .tail:return XYZ(0,0.55,0.28)
        case .apron:return XYZ(0.18,2.16,-16.83)
        case .cockpit:return XYZ(0,0.741,-13)
        case .chase:return XYZ(0,1.25,-0.992)
        case .display:return XYZ(0,0.741,-0.364)
        }
    }
    var bearing:simd_quatf {
        let z=eye-aim
        return simd_quatf(angle:-atan2(z.x,z.z),axis:up)
    }
}

/// The helmet passes over the eyes beside the car. Move the observer to
/// the seat only after the shell has cleared the padded opening.
struct HelmetFitting {
    static let eye=XYZ(-2.418,1.321,0.491)
    static let aim=XYZ(0,0.64,-0.896)
    static let atSeat:Float=0.741
    static var bearing:simd_quatf {
        let z=eye-aim
        return simd_quatf(angle:-atan2(z.x,z.z),axis:up)
    }
    var t:Float
    var fraction:Float {smooth(0.26,0.66,t)}
    var turn:Float {smooth(0.07,0.505,t)}
    var pin:XYZ {XYZ(-0.038,0.009,0)}
    var shield:simd_quatf { simd_quatf(angle:0.051+0.662*smooth(0.12,0.545,t),axis:XYZ(0,0,-1)) }
    var position:XYZ {
        let lift = smooth(0.17,0.515,t)
        let settle = smooth(0.59,0.818,t)
        return XYZ(0.124*(1-turn), -0.042+0.325*lift-0.283*settle,
                   -0.623+0.092*turn+0.531*fraction)
    }
    var orientation:simd_quatf {
        // Helm1 was baked on the shelf with a +90° yaw. Its chin points
        // along local -X. Undo that yaw, tilt the neck opening toward the
        // wearer, lift it above the brow and then lower it straight down.
        let yaw = -0.36 - (Float.pi*0.5-0.36)*turn
        let pitch = (0.085+0.577*smooth(0.17,0.475,t))*(1-smooth(0.47,0.678,t))
        return simd_quatf(angle:yaw,axis:up)*simd_quatf(angle:pitch,axis:XYZ(0,0,1))
    }
    var visible:Bool { t<0.709 }
    var opacity:Float { smooth(0,0.097,t)*(1-smooth(0.624,0.708,t)) }
    var beside:Bool { t<Self.atSeat }
}

/// The pose parameter of one rigid assembly. Each trajectory ends at its authored
/// CAD coordinates. No offsets accumulate when the mechanism is played again.
struct PartFlight:Codable,Sendable {
    let name:String
    let family:String
    let start:Float
    let end:Float
    let offset:[Float]
    let bend:[Float]
    let axis:[Float]
    let spin:Float
    let lane:String
    let pivot:[Float]
    var origin:XYZ { XYZ(pivot[0],pivot[1],pivot[2]) }
    var valid:Bool {
        let vectors=[offset,bend,axis,pivot]
        return vectors.allSatisfy({$0.count==3 && $0.allSatisfy({$0.isFinite && abs($0)<2000})}) &&
            !name.isEmpty && start>=0 && end<=1 && start<end && spin.isFinite &&
            ["static","wheel","car","steer","shutter","lamp","visor","meter","tool","dial","course","cloud","flag","horizon","mirror"].contains(lane)
    }
    func pose(_ progress:Float) -> (XYZ,simd_quatf) {
        let p=sat((progress-start)/(end-start))
        if p>=1 { return (origin,simd_quatf(angle:0,axis:up)) }
        // Ease both ends, favour the final straight approach along an axle.
        let u=smooth(0,1,p)
        let arc=u*(1-u)*(1-u)*6.75
        var pos=origin+XYZ(offset[0],offset[1],offset[2])*(1-u) + XYZ(bend[0],bend[1],bend[2])*arc
        // Seat the wheel on centre before its inboard lip meets the brake.
        if name.hasSuffix("Rim") || name.hasSuffix("Slick") || name.hasSuffix("Lock") {
            let line = 1 - smooth(0,0.49,p)
            pos.y=origin.y+offset[1]*line
            pos.z=origin.z+offset[2]*line
        }
        let rot=simd_quatf(angle:spin*(1-u),axis:unit(XYZ(axis[0],axis[1],axis[2])))
        return (pos,rot)
    }
}

/// Derived from the maximum instantaneous derivative across all parts.
/// Each sample is seconds per unit of progress, not a change in the shape
/// of a trajectory. Slow down as the cylinder heads and sidepods pass.
enum AssemblyPace {
    private static let wheel:[Float] = Array(repeating:2.058,count:30)+[
        2.1,2.351,2.462,2.487,2.487,2.486,2.401,2.185,2.058,2.058,2.058]
    private static let body:[Float]=[
        5.438,5.438,5.438,5.438,5.438,5.438,5.438,5.438,5.438,5.438,
        5.438,5.438,5.806,6.074,6.09,6.359,6.359,7.184,7.223,7.223,
        6.779,6.725,5.663,5.438,5.438,5.438,5.438,5.438,5.438,6.203,
        6.94,6.973,6.973,6.718,5.681,5.658,5.592,5.438,5.438,5.438,5.438]
    static func step(_ x:Float,_ seconds:Float,rim:Bool=false)->Float {
        let table=rim ? wheel:body
        func period(_ a:Float)->Float {
            let u=sat(a)*40
            let i=min(39,Int(u))
            return table[i]+(u-Float(i))*(table[i+1]-table[i])
        }
        let p=period(x)
        return sat(x+seconds/period(x+0.5*seconds/p))
    }
}
struct PitRun {
    enum Step:Equatable { case wheel,car,complete,helmet,ignition }
    private(set) var step = Step.wheel
    // Cutaway motion is separate from the install clock. It can never drive the
    // car, open the bay or unlatch an already seated part.
    private(set) var sectionRequested=false
    private(set) var section:Float=0
    private(set) var angle:Float=0
    var canStudy:Bool {step == .car && !openingBay && car==0 && !auto && !active}
    mutating func sectionToggle() {
        guard canStudy else {return}
        sectionRequested.toggle()
    }
    mutating func endStudy() {sectionRequested=false;section=0;angle=0}
    let circuit:RacingCircuit?
    init(circuit:RacingCircuit?=nil) { self.circuit=circuit }
    private(set) var drive=LapDrive()
    private(set) var inSeat:Float=0
    private(set) var fitting=HelmetFitting(t:0)
    private(set) var holdingLatch=false
    private(set) var gripSides:Int=0
    var green:Bool {step == .ignition && fireTime>=Self.releaseAt}
    static let releaseAt:Float=6.06
    static let firstLamp:Float=3.16
    static let lampStep:Float=0.52
    /// During full disassembly the previously installed corner also separates.
    /// Keep the introductory on-axis installation independent of the other wheels.
    var frontLeft:Float { min(wheel,sat((car-0.434)/0.438)) }
    var canChase:Bool {green && drive.distance>16}
    var speed:Float {drive.speed}
    var gear:Int {drive.gear}
    private(set) var wheel:Float=0,car:Float=1,visor:Float=0,elapsed:Float=0
    private(set) var fireTime:Float=0, steer:Float=0, throttle:Float=0
    private(set) var active=false
    private(set) var auto=false
    private(set) var hint:Float=0
    private(set) var justLanded=false
    private var needsRelease=true
    private var releaseTime:Float=0
    private var forcedVisor=false
    private var fittingRequested=false
    private(set) var openingBay=false
    private var requestTime:Float=0
    // Fully reversible service. Piston rings and all four camshafts separate.
    static let servicePose:Float=0
    mutating func serviceBay(automatic:Bool) {
        guard step == .complete else {return}
        endStudy()
        step = .car
        openingBay=true
        // An explicit pull or button has already been released and armed.
        // Keep the fist guard for involuntary carry-through.
        if automatic {latchTime=0}
        requestTime=0
        auto=automatic
        active=false
        needsRelease=false
    }
    private(set) var latchTime:Float=0
    var isInsideCar:Bool { step == .helmet || step == .ignition }
    var complete:Bool { step == .complete || isInsideCar }
    // Once the door is fully open it stays open until the next assembly.
    private(set) var pitOpen=false
    var shutter:Float { pitOpen ? 1 : (step == .ignition ? smooth(0.65,3.63,fireTime):0) }
    var running:Bool { step == .ignition && fireTime>0.42 }
    var rpm:Float {
        guard step == .ignition else { return 0 }
        if green && gear>0 {return drive.engineRPM}
        let idle:Float=3740+65*sin(17*fireTime)+38*sin(9.47*fireTime)
        let flash:Float=4650*smooth(0.13,0.67,fireTime)*(1-smooth(0.67,1.65,fireTime))
        return min(13900, smooth(0.12,0.51,fireTime)*(idle+flash) + throttle*(green ? 5150:4630))
    }
    mutating func halt() {
        requestTime=0
        drive.hold();gripSides=0
        auto=false; active=false;needsRelease=true;releaseTime=0;hint=0;forcedVisor=false
    }
    mutating func requestSeat() {
        guard step == .complete else { return }
        drive=LapDrive();inSeat=0;holdingLatch=false
        fitting=HelmetFitting(t:0); fittingRequested=false
        step = .helmet; halt();visor=0;fireTime=0;steer=0;throttle=0
    }
    mutating func leaveSeat() {
        guard isInsideCar else { return }
        drive=LapDrive();inSeat=0;holdingLatch=false
        fitting=HelmetFitting(t:0); fittingRequested=false
        step = .complete;halt();visor=0;fireTime=0;steer=0;throttle=0
    }
    mutating func button() {
        switch step {
        case .wheel,.car:
            if auto || active { halt() }
            else { auto=true;needsRelease=false }
        case .helmet:forcedVisor=true
        case .ignition: auto.toggle()
        case .complete:break
        }
    }
    mutating func update(_ seconds:Float, held:Bool, exposure:Float=0, swipe:Bool=false, partial:Float=0, turn:Float?=nil, sides:Int=0, slow:Bool=false, atEngine:Bool=false) {
        justLanded=false
        guard seconds>0,seconds.isFinite else { return }
        let dt=min(seconds,0.056)
        let d=dt*(slow && !isInsideCar ? Float(0.66):1)
        if isInsideCar {inSeat+=dt}
        elapsed+=dt
        latchTime=max(0,latchTime-dt)
        if !held {
            releaseTime+=dt
            if releaseTime>0.125 { needsRelease=false }
        } else { releaseTime=0 }
        let grip = held && !needsRelease
        gripSides = grip ? (sides & 3):0
        active=false
        switch step {
        case .wheel,.car:
            if grip || auto {sectionRequested=false}
            if sectionRequested || section>0 {
                let u:Float=sectionRequested ? d/1.76:-d/1.12
                section=sat(section+u)
                if section>0.87 {
                    let rate:Float=slow ? 1.442:3.518
                    angle=(angle+dt*rate*smooth(0.87,1,section)).truncatingRemainder(dividingBy:4*Float.pi)
                }
                if section==0 {angle=0}
                if section>0 {active=grip || auto;return}
            }
            let moving=(grip || auto) && latchTime<=0
            active=moving
            let intent:Float = moving ? 1 : (needsRelease ? 0 : sat(exposure)*0.61)
            hint += (intent-hint)*(1-exp(-17*dt))
            if moving {
                if step == .wheel { wheel=AssemblyPace.step(wheel,d,rim:true) }
                else if openingBay {
                    car=max(Self.servicePose,AssemblyPace.step(car,-d))
                    if car<=Self.servicePose {
                        openingBay=false;justLanded=true;latchTime=0.48;halt()
                    }
                } else { car=AssemblyPace.step(car,d) }
                if step == .wheel && wheel>=1 {
                    step = .complete;justLanded=true;latchTime=0.47;halt()
                } else if step == .car && car>=1 {
                    step = .complete;justLanded=true;latchTime=0.55;halt()
                }
            }
        case .complete:
            if atEngine && grip && latchTime==0 {
                requestTime+=dt
                if requestTime>=0.36 { serviceBay(automatic:false) }
            } else {requestTime=0}
        case .helmet:
            if swipe { forcedVisor=true }
            // A very early stroke is accepted, but must never teleport the
            // shell through the eyes or start the engine outside the car.
            if forcedVisor || partial>0.15 { fittingRequested=true }
            fitting.t=slow ? 1:min(1,fitting.t+dt*(fittingRequested ? 1.26:0.441))
            let target:Float=forcedVisor ? 1:min(0.88,sat(partial))
            if inSeat>0.30 && fitting.t>=0.767 {
                let velocity:Float = slow ? 1.27:(forcedVisor ? 1.97:4.6)
                visor+=max(-d*2.68,min(d*velocity,target-visor))
            }
            holdingLatch=forcedVisor && visor>0.897
            if forcedVisor && visor>0.998 {
                visor=1;fireTime=0;step = .ignition;halt();justLanded=true
            }
        case .ignition:
            fireTime+=d
            if fireTime>=3.63 {pitOpen=true}
            // A deliberate grasp always hands control back to the driver.
            if grip && auto {auto=false}
            let press=fireTime>1.29 && (grip || auto)
            if green,let circuit {
                drive.run(circuit,dt:dt,gas:press,turn:turn,comfort:slow,manual:!auto)
                steer=drive.steer
                throttle=drive.throttle
                active=press || speed>0
            } else {
                let gas:Float=press ? 1:0
                throttle+=(gas-throttle)*(1-exp(-(gas>0 ? 4.6:5.2)*dt))
                let steering:Float = turn.map{ $0.isFinite ? min(1.45,max(-1.45,$0)):0 } ?? 0
                steer = auto ? 0 : -steering
            }
        }
    }
}
