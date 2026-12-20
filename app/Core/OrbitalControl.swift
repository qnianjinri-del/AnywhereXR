import Foundation
import simd

// Continuous metric contacts. A missing observation can stop motion but never cause a jump.
struct OrbitTips {
    struct Sample {
        var down=false
        var time = -10.0
        var world=XYZ.zero
        var generation:UInt32=0
        mutating func read(_ gap:Float?,_ point:XYZ?,_ stamp:Double) {
            guard let gap,let point,finite3(point),gap.isFinite,gap>=0,gap<0.2,
                  stamp.isFinite, stamp>=time else {down=false;return}
            if stamp-time>0.165 {down=false}
            let next=gap<(down ? 0.039:0.027)
            if next && !down {generation &+= 1}
            world=point; down=next;time=stamp
        }
        func valid(_ now:Double)->Bool {down && now>=time-0.005 && now-time<0.156}
    }
    var left=Sample(),right=Sample()
    mutating func update(_ isRight:Bool,gap:Float?,point:XYZ?,now:Double) {
        if isRight {right.read(gap,point,now)}
        else{left.read(gap,point,now)}
    }
    mutating func release(){left.down=false;right.down=false}
    func pose(_ now:Double,from origin:XYZ,orientation:simd_quatf)->ArcGrip {
        let l=left.valid(now),r=right.valid(now)
        func project(_ p:XYZ)->XYZ {orientation.inverse.act(p-origin)}
        var grip=ArcGrip()
        if l {grip.left=project(left.world);grip.tag |= (UInt64(left.generation)&0x7fffffff)+1}
        if r {grip.right=project(right.world);grip.tag |= ((UInt64(right.generation)&0x7fffffff)+1)<<32}
        return grip
    }
}
struct ArcGrip {
    var tag:UInt64=0
    var offer:XYZ?
    var offeredRight=false
    var left:XYZ?
    var right:XYZ?
    var dual: Bool {left != nil && right != nil}
    var focus:XYZ? { if let left,let right {return (left+right)*0.5};return right ?? left }
    var reach:Float {if let left,let right {return simd_distance(left,right)};return 0}
}
enum ArcStop: String,CaseIterable {
    case bridge="驾驶舱", rail="舱外", lock="对接台", apex="掠过外环"
    var index:Int {switch self {case .bridge:return 0;case .rail:return 1;case .lock:return 2;case .apex:return 3}}
    var eye:XYZ {
        switch self {
        case .bridge:return XYZ(0,0,1.52)
        case .rail:return XYZ(0,0,-6.12)
        case .lock:return XYZ(0,0,-12.27)
        case .apex:return XYZ(-8.5,2.1,-52.5)
        }
    }
}
struct ArcMotion {
    private(set) var start:XYZ
    private(set) var goal:XYZ
    private var elapsed:Float=0
    private(set) var duration:Float
    // Cost along the actual 3-D path. Slow through the aperture and over the grappling mast.
    // Stored once per trip. Time to position uses an inverse lookup, independent of frame rate.
    private var costs=[Float]()
    private let soften:Float=0.205
    private static func lift(_ z:Float)->Float {
        let u = -z
        return (3.09*smooth(12.28,16.35,u)+1.66*smooth(15.07,18.43,u))*(1-smooth(21.15,37.7,u))
    }
    private static func outside(_ z:Float)->Float {
        let d=max(0,-z-20.6)
        return d*d/(d+9.3)
    }
    private func point(_ f:Float)->XYZ {
        if f<=0 {return start}
        if f>=1 {return goal}
        let z=start.z+(goal.z-start.z)*f
        let a=Self.outside(start.z),b=Self.outside(goal.z)
        // A manual offset never enters the service truss. Paths within survey space are chords.
        var q=f
        if min(a,b)<0.00001 && abs(a-b)>0.00001 {
            q=sat((Self.outside(z)-a)/(b-a))
        }
        let x=start.x+(goal.x-start.x)*q
        let y=(start.y-Self.lift(start.z))*(1-q)+(goal.y-Self.lift(goal.z))*q+Self.lift(z)
        return XYZ(x,y,z)
    }
    init(_ p:XYZ,_ q:XYZ,_ seconds:Float) {
        start=p;goal=q;duration=max(0.0001,seconds)
        let count=max(48,Int(simd_distance(p,q)*6.5)+1)
        costs.reserveCapacity(count+1)
        costs.append(0)
        var previous=p,amount:Float=0
        for k in 1...count {
            let next=point(Float(k)/Float(count))
            let z = -0.5*(previous.z+next.z)
            let limit:Float=1.98+1.08*smooth(2.6,10.3,z)+3.15*smooth(18,33,z)
            amount+=simd_distance(previous,next)/limit
            costs.append(amount)
            previous=next
        }
        duration=max(duration,amount/(1-soften))
    }
    var done:Bool {elapsed>=duration}
    var position:XYZ {
        if done {return goal}
        if elapsed<=0 {return start}
        let t=sat(elapsed/duration)
        let s=min(t,1-t)
        let k=s/soften
        // Integral of smoothstep velocity, giving zero acceleration at both ends and at cruise.
        let v=(s<soften ? s*k*k*(1-k*0.5) : s-soften*0.5)/(1-soften)
        var lo=0, hi=costs.count-1
        let cost=(t<0.5 ? v:1-v)*costs[hi]
        while hi-lo>1 {
            let mid=(hi+lo)>>1
            if cost>=costs[mid] {lo=mid}else{hi=mid}
        }
        let u=sat((cost-costs[lo])/max(1e-8,costs[hi]-costs[lo]))
        return point((Float(lo)+u)/Float(costs.count-1))
    }
    mutating func tick(_ dt:Float) {if dt>0 && dt.isFinite {elapsed=min(duration,elapsed+dt)}}
}
// Manual survey rail. Its origin and normal are in the drum's coordinate frame.
// Spline translation only: the user's head, never the guide, supplies orientation.
struct ArcSurvey {
    static let pivot=XYZ(21,14,-93)
    static let axes=simd_quatf(angle:0.47,axis:XYZ(0,0,1))*simd_quatf(angle:-0.99,axis:XYZ(1,0,0))
    static let initial=axes.inverse.act(ArcStop.apex.eye-pivot)
    private(set) var line:Float=0
    private(set) var approach:Float=0
    private var velocity=SIMD2<Float>.zero
    private var stepped=false
    private(set) var driving=false
    var eye:XYZ {
        if line==0 && approach==0 {return ArcStop.apex.eye}
        let start=Self.initial
        let theta=atan2(start.y,start.x)+line/45.283
        let depth=smooth(0,13.2,approach)
        let r=hypot(start.x,start.y)-4.71*depth
        return Self.pivot+Self.axes.act(XYZ(cos(theta)*r,sin(theta)*r,start.z-approach))
    }
    mutating func stop() {velocity = .zero;stepped=false;driving=false}
    mutating func step(_ x:Float,_ z:Float) {
        line=min(34.5,max(-14.8,line+x))
        approach=min(13.2,max(-5.8,approach+z))
    }
    mutating func handle(_ v:XYZ,_ dt:Float,reduced:Bool) {
        func axis(_ d:Float,lo:Float,hi:Float)->Float {
            (d<0 ? -1:1)*smooth(lo,hi,abs(d))
        }
        let horizontal=axis(v.x,lo:0.026,hi:0.158)
        let forward=axis(-v.z,lo:0.041,hi:0.168)
        let intent=SIMD2<Float>(horizontal,forward)
        if reduced {
            if !stepped && simd_length(intent)>0.69 {
                step(horizontal*4.77,forward*3.1)
                stepped=true
            }
            return
        }
        let speed:Float=4.93-2.05*smooth(0,13.2,approach)
        let target=intent/max(1,simd_length(intent))*SIMD2<Float>(speed,2.86)
        velocity+=(target-velocity)*(1-exp(-dt*5.9))
        if simd_length(velocity)<0.021 {velocity = .zero}
        let old=eye
        step(velocity.x*dt,velocity.y*dt)
        driving=simd_distance(eye,old)>dt*0.022
    }
}
struct ArcFlight {
    var seconds:Float=0
    var stop:ArcStop = .bridge
    var eye=ArcStop.bridge.eye
    private var trip:ArcMotion?
    var moving:Bool {trip != nil}
    var window:Float=0
    var lever:Float=0
    var assist:Float?
    private var releaseTime:Float=0
    var handEngaged=false
    private var last=ArcGrip()
    private var beginPoint:XYZ?
    private var reference:Float=0
    private var span:Float=0
    private var bearing:Float=0
    private var axis=0
    private var integrated:Float=0
    private var origin:XYZ = .zero
    var roll:Float=0
    var rotation:Float=0
    var sun:Float = -0.445
    var timeOverride:Float?
    var onDawn:Bool {sun > -0.28}
    var dock:Float=0
    var dockGoal:Float=0
    var unfold:Float=0
    var dwell:Float=0
    var cruise:Float=0
    var retracting=false
    var armX:Float = -0.61
    var armY:Float=0.37
    var aiming=false
    var captured:Bool {dock>0.996 && dockGoal>0.9}
    var engaged:Bool {dockGoal>0.5 || dock>0.001}
    var deploying:Bool {captured && unfold<0.996}
    var locked:Bool {captured && !deploying}
    var signalAge:Float = -10
    var motor:Float=0
    var centered:Bool {hypot(armX,armY)<0.29}
    var fine:Bool {stop == .lock && !moving && !onPath && !engaged && cruise>0.965}
    var ready:Bool {window>0.987 && lever>0.997}
    var survey=ArcSurvey()
    var moon=Tellurion()
    var destination:XYZ {stop == .apex ? survey.eye:stop.eye}
    var onPath:Bool {simd_distance(eye,destination)>0.0021}
    var sliding:Bool {survey.driving}
    var holdAction:Bool {
        // A stationary, brief pinch over the target is still eligible for the second tap.
        // A drag or a settled grapple consumes the contact until the fingers separate.
        if axis != 0 || moon.rotating {return true}
        guard aiming,let p=last.focus else{return false}
        return dwell>0.135 || simd_distance(p,origin)>0.033
    }
    var closeCommand:Bool {assist.map{$0>0.5} ?? (window>0.62)}
    var targetDay:Bool {timeOverride.map{$0 > -0.28} ?? onDawn}
    mutating func nudge(_ x:Float,_ near:Float,reduced:Bool) {
        guard stop == .apex,!moving,!onPath else{return}
        release()
        moon=Tellurion()
        if x==0 && near==0 {survey=ArcSurvey()}else{survey.step(x,near)}
        if reduced {eye=survey.eye}
        else {trip=ArcMotion(eye,survey.eye,max(1.82,simd_distance(eye,survey.eye)*0.403))}
    }
    mutating func pause(){trip=nil}
    var hint:String {
        if moving {return "悬停"}
        if moon.showing {return "收起月球"}
        if sliding {return "松开停下"}
        if onPath {return "继续航行"}
        switch stop {
        case .bridge:
            if assist != nil {return "暂停开合"}
            if window<0.987 {return "开启星窗"}
            return ready ? "出舱":"舵台收起中"
        case .rail:return "前往对接台"
        case .lock:
            if retracting {return "离泊中"}
            if deploying {return "展开翼面"}
            if dockGoal>0 && !captured {return "对接中"}
            if aiming {return centered ? "保持":"移到中心"}
            return locked ? "掠过外环":"牵引对接"
        case .apex:return "回到舱内"
        }
    }
    mutating func release() {
        survey.stop()
        last=ArcGrip();handEngaged=false;beginPoint=nil;aiming=false;axis=0;integrated=0;dwell=0
    }
    mutating func move(to goal:ArcStop,reduced:Bool,instant:Bool=false) {
        if goal != .bridge && window<0.985 {return}
        if goal != .bridge { window=1;lever=1;assist=nil }
        release()
        survey=ArcSurvey();moon=Tellurion()
        let length=simd_distance(eye,goal.eye)
        stop=goal
        if instant || reduced || length<0.07 {eye=goal.eye;trip=nil}
        else { trip=ArcMotion(eye,goal.eye,length>22 ? 14.8 : min(8.3,1.7+length*0.647)) }
    }
    mutating func open(_ value:Bool,fast:Bool=false) {
        guard stop == .bridge,!moving,!onPath else{return}
        release()
        if fast {window=value ? 1:0;lever=window;assist=nil}
        else {assist=value ? 1:0}
    }
    mutating func advance(reduced:Bool) {
        if moving {trip=nil;return}
        if moon.showing {moon.close();release();return}
        if onPath {
            if reduced {eye=destination}
            else {trip=ArcMotion(eye,destination,min(14.8,1.1+simd_distance(eye,destination)*0.581))}
            return
        }
        switch stop {
        case .bridge:
            if window<0.987 {
                if assist != nil {assist=nil} else {open(true)}
            } else if ready {move(to:.rail,reduced:reduced)}
        case .rail:move(to:.lock,reduced:reduced)
        case .lock:
            if locked {move(to:.apex,reduced:reduced)}
            else if !engaged && !retracting {dockGoal=1}
        case .apex:move(to:.bridge,reduced:reduced)
        }
    }
    mutating func undock(){
        guard stop == .lock, locked, !moving else{return}
        release();dockGoal=0;retracting=true
    }
    mutating func alternateSky() { timeOverride = targetDay ? -0.66:0.56 }
    private static func angle(_ p:XYZ)->Float {
        // Relative to the handwheel projected into the working plane, in the seated user's frame.
        atan2(p.y+0.238,p.x)
    }
    mutating func control(_ input:ArcGrip,dt:Float,reduced:Bool) {
        guard let point=input.focus,!moving,!onPath else {release();return}
        if input.tag != last.tag || beginPoint==nil {
            survey.stop();aiming=false;dwell=0
            last=input;beginPoint=point;span=input.reach;reference=stop == .bridge ? window:sun
            handEngaged=true;axis=0;integrated=0;bearing=Self.angle(point);origin=point;return
        }
        guard let previous=last.focus,simd_distance(point,previous)<0.124,
              abs(input.reach-last.reach)<0.193 else {release();return}
        last=input
        let v=point-origin
        if input.dual {
            let diff=input.reach-span
            guard abs(diff)>0.007 || axis==4 else{return}
            axis=4
            if stop == .bridge {window=sat(reference+diff/0.29);assist=nil}
            else {timeOverride=max(-0.75,min(0.85,reference+diff*4.4))}
            return
        }
        if stop == .bridge {
            let t=Self.angle(point)
            var delta=atan2(sin(bearing-t),cos(bearing-t));bearing=t
            let radius=hypot(point.y+0.238,point.x)
            if radius<0.057 || abs(delta)>0.77 {delta=0}
            integrated+=delta
            if axis==0 {
                if abs(v.y)>0.014 && abs(v.y)>abs(v.x)*0.97 {axis=1}
                else if abs(v.x)>0.016 && abs(v.x)>abs(v.y)*1.20 {axis=2}
                else if abs(integrated)>0.16 {axis=3}
                if axis==1 && abs(origin.x)>0.078 && origin.x>0 && v.y<0 && reference<0.05 {axis=3}
            }
            guard axis>0 else{return}
            let drive:Float=axis==1 ? v.y/0.218:axis==2 ? v.x/0.247:integrated/1.49
            if abs(drive)>0.025 {assist=nil}
            window=sat(reference+drive)
        }else if stop == .apex {
            if abs(v.x)>0.026 || abs(v.z)>0.041 || axis==7 {
                axis=7;survey.handle(v,dt,reduced:reduced);eye=survey.eye
            }
        }else if stop == .lock && fine {
            aiming=true
            let a:Float=1-exp(-dt*10)
            armX+=(max(-1,min(1,point.x*3.5))-armX)*a
            armY+=(max(-1,min(1,(point.y+0.16)*4.7))-armY)*a
            let rawRadius=hypot(point.x*3.5,(point.y+0.16)*4.7)
            if centered && rawRadius<0.357 {dwell+=dt} else {dwell=0}
            if dwell>0.345 || (dwell>0.085 && v.z>0.072) {dockGoal=1;aiming=false;dwell=0}
        }else if stop != .bridge && (stop != .lock || locked) {
            if stop == .lock && locked && axis==0 && -v.z>0.04 && -v.z>1.2*abs(v.y) {axis=8}
            if axis==8 {
                if -v.z>0.154 {undock()}
            }else if abs(v.y)>0.018 || axis==6 {
                axis=6;timeOverride=max(-0.72,min(0.84,reference+v.y*4.9))
            }
        }
    }
    mutating func tick(_ sample:ArcGrip,dt delta:Float,reduced:Bool) {
        guard delta.isFinite,delta>0 else{return}
        let dt=min(0.075,delta);seconds+=dt
        if var t=trip {
            t.tick(dt)
            eye=t.position;trip=t.done ? nil:t
        }
        let mayShow=stop == .apex && !moving && !onPath
        // Finish an intentional near-full pull on release, not a paused
        // motor command. A left/right stagger also ends the original pull.
        let letGo = sample.focus == nil || sample.tag != last.tag
        if stop == .bridge && !moving && !onPath && axis != 0 && letGo && assist == nil
            && window >= 0.85 && window < 1 && window-reference > 0.03 {
            assist=1
        }
        if moon.tick(sample,available:mayShow,dt:dt,reduced:reduced) {
            release()
        }else{control(sample,dt:dt,reduced:reduced)}
        if let aim=assist {
            let diff=aim-window
            window+=max(-dt*0.395,min(dt*0.395,diff))
            if abs(window-aim)<0.0003 {window=aim;assist=nil}
        }else if !handEngaged {
            if window>0.962 {window=1}
            if window<0.023 {window=0}
        }
        if window>0.982 {releaseTime+=dt}else{releaseTime=0}
        let target:Float=(releaseTime>0.37 || moving || onPath || stop != .bridge || (window==1 && lever>=0.99)) ? 1:0
        lever+=max(-dt*0.98,min(dt*0.81,target-lever))
        if !reduced {
            roll=(roll+dt*0.0223).truncatingRemainder(dividingBy:tau)
            rotation=(rotation+dt*0.00059).truncatingRemainder(dividingBy:tau)
        }
        let day=timeOverride ?? (-0.455+0.553*smooth(0.19,0.997,window))
        sun+=max(-dt*0.24,min(dt*0.24,day-sun))
        let standby=smooth(6.48,11.96,-eye.z)
        cruise=reduced ? standby:cruise+max(-dt*0.586,min(dt*0.68,standby-cruise))
        if (cruise>0.98 || dockGoal == 0) && (dockGoal>0 || unfold<0.001) {
            dock+=max(-dt*0.31,min(dt*0.308,dockGoal-dock))
        }
        if dock<=0.0001 && dockGoal==0 {retracting=false}
        let deployed:Float=captured ? 1:0
        unfold+=max(-dt*0.41,min(dt*0.371,deployed-unfold))
        if !captured {signalAge = -10}
        else if unfold>0.816 {
            if signalAge < -1 {signalAge = -0.62}
            signalAge+=dt
        }
        if !reduced {
            motor=(motor+dt*(2.8+2.35*smooth(0.08,0.5,dock))*(1-smooth(0.79,1,dock))).truncatingRemainder(dividingBy:tau)
        }
        if !aiming {
            let idleX:Float=engaged ? 0:-0.61
            let idleY:Float=engaged ? 0:0.37
            armX+=(idleX-armX)*(1-exp(-dt*(engaged ? 7.9:1.61)))
            armY+=(idleY-armY)*(1-exp(-dt*(engaged ? 7.9:1.61)))
        }
    }
    static let datum=XYZ(0,-0.157,-15.845)
    var berthRise:Float {
        let vis=smooth(0.1,0.99,cruise)
        return -1.96+vis*1.145+0.815*smooth(0.33,0.89,dock)
    }
    func shipPose(reduced:Bool)->(XYZ,simd_quatf) {
        let t:Float=reduced ? 0:seconds
        let free=1-smooth(0.002,0.868,dock)
        let show=smooth(0,1,cruise)
        let parked=XYZ(-15.8,1.54,-7.94)
        let lateral=armX*1.937+(aiming || reduced ? 0:0.10*sin(t*0.701))
        let vertical=armY*1.18+0.152+(aiming || reduced ? 0:0.083*sin(t*1.36))
        var v=parked+(XYZ(lateral,vertical,-2.34)-parked)*show
        v*=free
        v.y+=0.619*sin(.pi*smooth(0.06,0.95,dock))
        let yaw:Float=0.48*(1-show)-armX*0.207
        let roll:Float=(0.069*sin(0.82*t)-armX*0.154)*show
        let pitch:Float=0.044*sin(0.57*t)+0.061*armY
        let orientation=simd_quatf(angle:yaw*free,axis:up)*simd_quatf(angle:pitch*free,axis:XYZ(1,0,0))*simd_quatf(angle:roll*free,axis:XYZ(0,0,1))
        return (Self.datum+v,orientation)
    }
}
