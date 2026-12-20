import Foundation
import simd

/// One geometric source for road mesh, steering, lap gates and displays.
/// Arc length runs in metres. A point in car space maps into course space
/// by [right, normal, -tangent, position]. Positive curvature turns right.
struct RaceFrame:Sendable {
    var p:XYZ = .zero
    var forward=XYZ(0,0,-1)
    var right=XYZ(1,0,0)
    var k:Float=0
    var halfWidth:Float=6
    var offset:Float=0, heading:Float=0, arc:Float=1
    var normal:XYZ { unit(simd_cross(right,forward),fallback:up) }
    var local:simd_quatf {
        simd_quatf(simd_float3x3(columns:(right,normal,-forward))).normalized
    }
    init() {}
    init(_ a:[Float]) {
        p=XYZ(a[1],a[2],a[3])
        forward=unit(XYZ(a[4],a[5],a[6]))
        right=unit(XYZ(a[7],a[8],a[9]))
        k=a[10];halfWidth=a[12]
    }
    func blend(_ b:RaceFrame,_ t:Float)->RaceFrame {
        var out=RaceFrame()
        out.p=p+(b.p-p)*t
        out.forward=unit(forward+(b.forward-forward)*t)
        let r=right+(b.right-right)*t
        out.right=unit(r-simd_dot(out.forward,r)*out.forward)
        out.k=k+(b.k-k)*t
        out.halfWidth=halfWidth+(b.halfWidth-halfWidth)*t
        return out
    }
}

/// Ground queries against the same indexed road, kerbs, resin floor and
/// apron as the renderer. Cells index triangles, not samples of the height.
/// A bank transition can be several centimetres below the chassis plane.
struct RoadBed:Sendable {
    struct Face:Sendable {
        let a:XYZ,ab:XYZ,ac:XYZ
        @inline(__always) func ride(_ p:XYZ,_ n:XYZ)->Float? {
            let d=simd_cross(n,ac)
            let det=simd_dot(ab,d)
            if abs(det)<0.0000001 {return nil}
            let off=p-a
            let u=simd_dot(off,d)/det
            if u < -0.00012 || u>1.00012 {return nil}
            let v=simd_cross(off,ab)
            let w=simd_dot(n,v)/det
            if w < -0.00012 || u+w>1.00012 {return nil}
            let h=simd_dot(ac,v)/det
            return abs(h)<0.175 ? h:nil
        }
    }
    private let faces:[Face]
    private let bins:[Int:[Int32]]
    @inline(__always) private static func cell(_ a:Float)->Int {Int(floor(a*0.5))}
    init(_ resource:URL) throws {
        let data=try Data(contentsOf:resource)
        guard data.count>3600,data.count%36==0,data.count<24_000_000 else {throw RacingCircuit.Fault.invalid}
        var field=[Face](),map=[Int:[Int32]]()
        field.reserveCapacity(data.count/36)
        try data.withUnsafeBytes { (buf:UnsafeRawBufferPointer) in
            let s=buf.bindMemory(to:Float.self)
            for i in stride(from:0,to:s.count,by:9) {
                let a=XYZ(s[i],s[i+1],s[i+2])
                let b=XYZ(s[i+3],s[i+4],s[i+5])
                let c=XYZ(s[i+6],s[i+7],s[i+8])
                let lo=simd_min(a,simd_min(b,c)),hi=simd_max(a,simd_max(b,c))
                guard (0..<9).allSatisfy({s[i+$0].isFinite && abs(s[i+$0])<4000}),
                      hi.x-lo.x<50,hi.z-lo.z<50 else {throw RacingCircuit.Fault.invalid}
                let index=Int32(field.count)
                field.append(Face(a:a,ab:b-a,ac:c-a))
                for x in Self.cell(lo.x-0.10)...Self.cell(hi.x+0.10) {
                    for z in Self.cell(lo.z-0.10)...Self.cell(hi.z+0.10) {
                        map[x*8192+z,default:[]].append(index)
                    }
                }
            }
        }
        bins=map;faces=field
    }
    @inline(__always) func support(_ p:XYZ,_ axis:XYZ)->Float {
        guard let options=bins[Self.cell(p.x)*8192+Self.cell(p.z)] else {return 0}
        var best:Float = -1
        for i in options {
            if let y=faces[Int(i)].ride(p,axis) { best=max(best,y) }
        }
        return best == -1 ? 0:best
    }
    static func tyre(_ i:Int)->XYZ {
        let side:Float=i%2==0 ? -1:1
        return i<2 ? XYZ(side*0.827,0,-1.7):XYZ(side*0.798,0,1.9)
    }
    func corners(_ at:RaceFrame)->SIMD4<Float> {
        let n=at.normal
        var h=SIMD4<Float>.zero
        for i in 0...3 {
            let w=Self.tyre(i)
            h[i]=support(at.p+at.right*w.x-at.forward*w.z,n)
        }
        return h
    }
}

final class RacingCircuit:Sendable {
    let surface:RoadBed
    struct Table:Decodable {
        var main:[[Float]],exit:[[Float]],merge:Float,timing:[Float],guide:[[Float]]
    }
    enum Fault:Error {case invalid}
    struct Section:Sendable {
        let path:[RaceFrame], length:Float, density:Float
        init(_ a:[[Float]]) throws {
            guard (20...20000).contains(a.count),let d=a.last?.first,
                  (100...20000).contains(d) else { throw Fault.invalid }
            let scale=Float(a.count-1)/d
            for (i,v) in a.enumerated() {
                guard v.count==13,v.allSatisfy({$0.isFinite}),abs(v[0]*scale-Float(i))<0.006,
                      abs(v[10])<1,(2...14).contains(v[12]) else {throw Fault.invalid}
                let t=XYZ(v[4],v[5],v[6]),r=XYZ(v[7],v[8],v[9])
                guard abs(simd_length(t)-1)<0.001,abs(simd_length(r)-1)<0.001,
                      abs(simd_dot(t,r))<0.001,simd_cross(r,t).y>0.9 else {throw Fault.invalid}
                if i>0 {
                    let last=a[i-1]
                    let d=simd_length(XYZ(last[1]-v[1],last[2]-v[2],last[3]-v[3]))
                    guard abs(d*scale-1)<0.012 else {throw Fault.invalid}
                }
            }
            density=scale;length=d;path=a.map(RaceFrame.init)
        }
        func at(_ distance:Float)->RaceFrame {
            let u=min(Float(path.count-1),max(0,distance*density))
            let i=min(path.count-2,Int(u))
            return path[i].blend(path[i+1],u-Float(i))
        }
    }
    let course:Section, lane:Section, merge:Float, timing:[Float]
    private let guide:[SIMD4<Float>]
    init(_ url:URL) throws {
        surface=try RoadBed(url.deletingLastPathComponent().appendingPathComponent("RideBed.bin"))
        let model=try JSONDecoder().decode(Table.self,from:Data(contentsOf:url))
        let a=try Section(model.main), b=try Section(model.exit)
        guard (0..<a.length).contains(model.merge),model.timing.count==3,
              model.timing[0]==0,model.timing[1]>model.merge,
              model.timing[2]>model.timing[1],model.timing[2]<a.length else {throw Fault.invalid}
        for (v,w) in [(a.at(0),a.at(a.length)),(b.at(b.length),a.at(model.merge)),(b.at(0),RaceFrame())] {
            guard simd_distance(v.p,w.p)<0.015,simd_dot(v.forward,w.forward)>0.9998,
                  simd_dot(v.right,w.right)>0.999 else {throw Fault.invalid}
        }
        guard model.guide.count == a.path.count else {throw Fault.invalid}
        var full=[SIMD4<Float>]()
        for (i,v) in model.guide.enumerated() {
            guard v.count==4,v.allSatisfy({$0.isFinite}),abs(v[0])<a.path[i].halfWidth-1.9,
                  abs(v[1])<0.18,abs(v[2])<0.037,(0.88...1.12).contains(v[3]) else {throw Fault.invalid}
            let q=SIMD4<Float>(v[0],v[1],v[2],v[3])
            if let prior=full.last,abs(q.x-prior.x)>0.201 {throw Fault.invalid}
            full.append(q)
        }
        guard full.first==full.last,abs(full[Int(model.merge*a.density)].x)<0.001 else {throw Fault.invalid}
        guide=full
        course=a;lane=b;merge=model.merge;timing=model.timing
    }
    func wrap(_ d:Float)->Float {
        var x=d.truncatingRemainder(dividingBy:course.length)
        if x<0 { x+=course.length }
        return x
    }
    func location(_ d:Float)->Float {wrap(merge+(d-lane.length))}
    func centre(_ d:Float)->RaceFrame {
        d<lane.length ? lane.at(d):course.at(location(d))
    }
    func at(_ d:Float)->RaceFrame {
        if d<lane.length {return lane.at(d)}
        let m=location(d)
        var g=course.at(m)
        let u=min(Float(guide.count-1),m*course.density)
        let i=min(guide.count-2,max(0,Int(u)))
        let q=guide[i]+(guide[i+1]-guide[i])*(u-Float(i))
        g.offset=q.x;g.heading=q.y;g.k=q.z;g.arc=q.w
        return g
    }
    /// Grip limit and a preview of the braking distance. It is genuinely
    /// distance based, including the slow 6.15 m radius left from the garage.
    func pace(_ d:Float,comfort:Bool)->Float {
        let cap:Float=comfort ? 26.6:87.5
        let brake:Float=comfort ? 6:21
        let lateral:Float=comfort ? 8.7:24.8
        var best=cap*cap
        for i in 0...33 {
            let dx=Float(i)*5.65
            if 2*brake*dx>=best {break}
            let s=d+dx
            var bound=cap
            if s<26.7 {bound=comfort ? 2.58:4.27}
            else if s<128 {bound=20.98}
            else if s<lane.length {bound=comfort ? 19:36.0}
            let g=at(s)
            let max2=lateral/max(0.0001,abs(g.k))
            best=min(best,min(max2,bound*bound)+2*brake*dx)
        }
        return sqrt(best)
    }
}

struct LapDrive:Sendable {
    private(set) var distance:Float=0, speed:Float=0
    private(set) var throttle:Float=0, brake:Float=0, lateral:Float=0, velocity:Float=0
    private(set) var steer:Float=0, shaft:Float=0, wheel:Float=0
    private(set) var gear=0, shiftHold:Float=0
    private(set) var clock:Float=0, lapTime:Float=0, previous:Float=0, fastest:Float=0
    private(set) var lap=0,sector=0
    private(set) var split:Float=0, splitAge:Float=99
    private(set) var at=RaceFrame()
    private(set) var pit=true,progress:Float=0
    private(set) var forwardBend:Float=0
    private(set) var flap:Float=0
    private(set) var wheelLift=SIMD4<Float>.zero
    // Practice, single car. The two entry boards in raceway.waypoints are
    // measured from the timing line, never from the visitor's service bay.
    static func inZone(_ x:Float)->Bool {
        (310..<420).contains(x) || (2076..<2206).contains(x)
    }
    static let hinge=XYZ(0,0.949,2.448)
    var flapMotion:simd_quatf {
        simd_quatf(angle:smooth(0,1,flap)*0.471,axis:XYZ(1,0,0))
    }
    private(set) var odometer:Double=0
    private var adjustment:Float=0
    private var timeAtLine:Float=0
    private var tick:Double=0,stage:Double=0
    // Hysteresis prevents flickering near an exposure boundary.
    func exposure(after previous:Int)->Int {
        let edges:[Float]=[4.7,15.6,31.6,50.2,70.7]
        var i=min(edges.count,max(0,previous))
        while i>0 && speed<edges[i-1]-1.24 {i-=1}
        while i<edges.count && speed>edges[i]+1.24 {i+=1}
        return i
    }
    var kph:Int {Int((3.6*speed).rounded())}
    var stop:Bool { speed<0.02 }
    static let bands:[Float]=[0,29.8,38.3,46.9,55.1,64.6,73.7,81.9,93.2]
    var engineRPM:Float {
        guard gear>0 else {return 0}
        let free:Float=3900+throttle*1340
        return max(free, min(13520,12900*speed/Self.bands[gear])) + 320*sat(shiftHold/0.094)
    }
    // The manual car uses its own steering rack and heading. The sampled
    // centreline is only a coordinate system for the road and its boundaries.
    // In particular a straight wheel cannot secretly follow the racing line.
    private var manualControl=false
    private(set) var headingError:Float=0
    private(set) var edgeLoad:Float=0
    private var fromHand:Float=0
    private var initialHeading:Float=0

    private mutating func changeMode(_ manual:Bool, on route:RacingCircuit) {
        guard manualControl != manual else { return }
        let ref=route.centre(distance)
        let yaw=atan2(simd_dot(at.forward,ref.right),simd_dot(at.forward,ref.forward))
        if manual {
            headingError=yaw
            fromHand=0
        } else {
            // Invert the automatic line's soft saturation for a continuous
            // return from any legal lateral position, even mid-corner.
            let line=route.at(distance)
            let m=max(0.1,line.halfWidth-1.36)
            let v=max(-0.997,min(0.997,lateral/m)), b=line.offset/m
            adjustment=m*atanh(max(-0.985,min(0.985,(v-b)/max(0.01,1-v*b))))
            velocity=0;initialHeading=yaw;fromHand=1
            edgeLoad=0
        }
        manualControl=manual
    }

    private mutating func manualStep(_ route:RacingCircuit, _ frame:RaceFrame,
                                    old:RaceFrame, roll:Float,
                                    dt:Float, input:Float, gentle:Bool) {
        // Positive input is clockwise. Both rendered axes point at the driver.
        // Variable steering ratio allows the tight garage hairpin without
        // making a small hand tremor a full-lock turn on a fast straight.
        steer = -input
        let lateralG:Float=gentle ? 11.5:31.0
        let maxK=min(0.176,lateralG/max(1,speed*speed))
        let curvature=sampledRack(input,limit:maxK)
        shaft = -atan(3.6*curvature)
        let deltaRoad = atan2(simd_dot(frame.forward,old.right),simd_dot(frame.forward,old.forward))
        let limit:Float=gentle ? 0.216:0.342
        let previous=headingError
        headingError=max(-limit,min(limit,headingError+roll*curvature-deltaRoad))
        // The garage doorway is narrower than the white lines on the lane.
        let margin=min(frame.halfWidth-1.38,0.56+6.3*smooth(6.2,21.8,distance))
        let boundary=max(0.21,margin)
        let q=abs(lateral)/boundary
        edgeLoad=smooth(0.74,1.0,q)
        let side:Float=lateral<0 ? -1:1
        let moving=smooth(0.03,1.8,speed)
        if headingError*side>0 && lateral*side>0.07 {
            // Start sliding along the boundary before reaching it. A look
            // ahead based on speed avoids a sudden yaw change at contact.
            let preview = min(0.42*boundary,abs(speed*sin(headingError))*0.22)
            let near=smooth(0.68,1.02,(abs(lateral)+preview)/boundary)
            headingError*=exp(-near*dt*moving*(5.7+0.105*speed))
        }
        // Constrain yaw in world space, not the relative angle to a banking
        // road. Do not rotate an already stationary car at the verge.
        let yawStep = dt * (gentle ? 0.79:1.27) * moving
        let delta = headingError-previous+deltaRoad
        headingError=previous-deltaRoad+max(-yawStep,min(yawStep,delta))
        let dx=roll*sin((previous+headingError)*0.5)
        let before=lateral
        lateral=max(-boundary,min(boundary,lateral+dx))
        velocity=(lateral-before)/max(0.00001,dt)
        at=frame
        at.p+=frame.right*lateral
        let rotation=simd_quatf(angle:-headingError,axis:frame.normal)
        at.forward=rotation.act(frame.forward)
        at.right=rotation.act(frame.right)
        at.arc=max(0.65,(1-lateral*frame.k)/max(0.8,cos(headingError)))
        at.heading=headingError
        at.offset=lateral
    }
    private func sampledRack(_ input:Float,limit:Float)->Float {
        let u=input/1.45
        return limit * u * (0.84+0.16*u*u)
    }

    mutating func hold() {
        speed=0;velocity=0;steer=0;throttle=0;brake=0;gear=0;shiftHold=0;flap=0
    }
    mutating func run(_ route:RacingCircuit,dt:Float,gas:Bool,turn:Float?,comfort:Bool,manual:Bool=false) {
        guard dt.isFinite,dt>0 else {return}
        changeMode(manual,on:route)
        let n=max(1,Int(ceil(dt*90)))
        let pace=route.pace(distance,comfort:comfort)
        let target=manual ? pace*(1-0.47*edgeLoad):pace
        let lock:Float=manual ? 1.45:1.05
        let intent=turn.flatMap{$0.isFinite ? max(-lock,min(lock,$0)):nil} ?? 0
        for _ in 0..<n {
            advance(route,dt/Float(n),gas,comfort,target,intent)
        }
        conform(route.surface)
    }
    // Use the axle means and a crossfall fitted to all four patches for
    // the rigid chassis. The remaining twist is taken up independently at
    // the uprights. No camera shake or cyclic height animation is added.
    private mutating func conform(_ bed:RoadBed) {
        let h=bed.corners(at)
        let front=(h.x+h.y)*0.5, rear=(h.z+h.w)*0.5
        let roll=(0.827*(h.y-h.x)+0.798*(h.w-h.z))/(2*(0.827*0.827+0.798*0.798))
        let rise=(front-rear)/3.6
        let n=at.normal
        at.p+=n*(front-1.70*rise)
        at.forward=unit(at.forward+n*rise)
        let r=at.right+n*roll
        at.right=unit(r-at.forward*simd_dot(r,at.forward))
        // Re-query after the chassis has pitched. Fit each contact to the
        // triangle under the centre rib and take up the sub-mm tread crown.
        let squash:Float=0.00091*smooth(0.04,1.25,distance)
        wheelLift=bed.corners(at)-SIMD4<Float>(repeating:squash)
    }


    private mutating func advance(_ route:RacingCircuit,_ dt:Float,_ gas:Bool,_ gentle:Bool,_ target:Float,_ input:Float) {
        let start=speed
        let attack=gas ? sat((target-speed)*0.63+0.18):0
        let request:Float=gas ? sat((speed-target)*0.56):(speed>0 ? 1:0)
        let deploy = !pit && gas && !gentle && speed>31 && request<0.035 && brake<0.05 &&
            abs(at.k)<0.0048 && Self.inZone(route.location(distance))
        flap=sat(flap+dt*(deploy ? 4.1:-6.65))
        let drag:Float=0.21+0.00082*(1-0.138*smooth(0,1,flap))*speed*speed
        let pulling:Float=distance<23 ? (gentle ? 1.82:3.35):(gentle ? 4.15:min(15.8,838/max(10,speed)))
        throttle+=(attack-throttle)*(1-exp(-dt*(attack>throttle ? 6.4:23)))
        if !gas && manualControl {throttle=0}
        brake+=(request-brake)*(1-exp(-dt*(!gas && manualControl ? 45:21)))
        let stopping:Float=gentle ? 7.5:(gas ? 26:20.5)
        let drive=throttle*(shiftHold>0.038 ? 0.24:1)*pulling
        let decel=drag+stopping*brake
        speed=max(0,min(90,speed+dt*(drive-decel)))
        if !gas && speed<0.145 {speed=0;throttle=0}
        shiftHold=max(0,shiftHold-dt)
        if gear==0 && (gas || !stop) {gear=1}
        if gear>0 && shiftHold<=0 {
            if gear<8 && speed>Self.bands[gear]*0.969 {gear+=1;shiftHold=0.094}
            else if gear>1 && speed<Self.bands[gear-1]*0.827 {gear-=1;shiftHold=0.084}
            else if !gas && stop {gear=0}
        }
        if gas || distance>0 { tick+=Double(dt);clock=Float(tick) }
        let roll=0.5*(speed+start)*dt
        // Distance is the station on the track. The inside tyre cuts a
        // shorter path than the centreline. Do not speed up around an apex.
        let travel=roll/at.arc
        odometer+=Double(roll)
        let old=distance
        stage+=Double(travel)
        // Rebase after each timed lap to avoid float precision loss on long sessions.
        let periodic=route.lane.length+route.course.length-route.merge
        let completed=max(0,lap-1)
        distance=Float(stage-Double(completed)*Double(route.course.length))
        wheel=(wheel-roll/0.358).truncatingRemainder(dividingBy:tau)
        pit=distance<route.lane.length
        let line:Float=lap==0 ? periodic:periodic+route.course.length
        splitAge+=dt
        if !pit && distance>=line {
            let remainder=(distance-line)/max(travel,0.0001)*dt
            let moment=clock-remainder
            if lap>0 {
                previous=moment-timeAtLine
                fastest=fastest>0 ? min(fastest,previous):previous
                split=previous;splitAge=remainder
                distance-=route.course.length
            }
            timeAtLine=moment;lap+=1;sector=0
        } else if lap>0 && sector<2 {
            let marker=periodic+route.timing[sector+1]
            if old<marker && distance>=marker {
                let past=(distance-marker)/max(travel,0.0001)*dt
                split=clock-timeAtLine-past;sector+=1;splitAge=past
            }
        }
        lapTime=clock-timeAtLine
        progress=pit ? 0:route.location(distance)/route.course.length
        forwardBend=route.at(distance+max(19,speed*1.24)).k
        if manualControl {
            manualStep(route,route.centre(distance),old:route.centre(old),roll:roll,
                       dt:dt,input:input,gentle:gentle)
            return
        }
        let s=route.at(distance)
        let lead=route.at(distance+max(2.9,speed*0.36))
        // Optional automatic demonstration only. The offline course verifier
        // can apply a known line offset to stress both edges of the circuit.
        let influence=smooth(route.lane.length-45,route.lane.length+18,distance)
        let margin=max(0,s.halfWidth-1.36)
        // Bias the automatic demonstration in the local tangent frame.
        // A smooth saturation at either edge keeps contact and release continuous.
        let targetX=margin*influence*max(-1.52,min(1.52,-input*1.47))
        let gain:Float=gentle ? 2.2:3.58
        let a=gain*gain*(targetX-adjustment)-2*gain*velocity
        let maxSide:Float=gentle ? 1.6:4.15
        velocity+=dt*max(-maxSide,min(maxSide,a))
        velocity=max(-speed*0.18,min(speed*0.18,velocity))
        let delta=velocity*dt
        adjustment=max(-8.2,min(8.2,adjustment+delta))
        let base=s.offset/max(0.1,margin)
        let u=tanh(adjustment/max(0.1,margin))
        let denom=1+base*u
        lateral=margin*(base+u)/denom
        let gripSlope=(1-u*u)/(denom*denom)
        at=s
        at.p+=s.right*lateral
        let correction=velocity*(1-base*base)*gripSlope/max(10,speed)
        let slip=asin(max(-0.36,min(0.36,gripSlope*s.heading+correction)))
        fromHand=max(0,fromHand-dt*1.5)
        headingError=slip+(initialHeading-slip)*smooth(0,1,fromHand)
        let rot=simd_quatf(angle:-headingError,axis:s.normal)
        at.forward=rot.act(s.forward)
        at.right=rot.act(s.right)
        let road:Float = -atan(3.6*(0.73*s.k+0.27*lead.k))
        let manual=input*(0.31-0.26*smooth(0,24,speed))
        shaft+=(max(-0.57,min(0.57,road+manual))-shaft)*(1-exp(-dt*10.5))
        steer+=(max(-1.96,min(1.96,road*4.76+input))-steer)*(1-exp(-dt*13))
    }
}

/// A short, damped chase arm. The lateral offset anticipates a corner using
/// the same 3-D path as the transmission. It has no effect on the car or
/// head tracker. All displacements vanish in Reduce Motion.
struct ChaseArm {
    private(set) var yaw:Float=0,reach:Float=0,rise:Float=0
    private var turnVelocity:Float=0
    mutating func advance(_ s:LapDrive,dt:Float,reduced:Bool) {
        if reduced {self=Self();return}
        let step=max(0,min(dt,0.052))
        let corner=s.at.k*0.71+s.forwardBend*0.29
        let w=9.1*smooth(4,28,s.speed)
        let target:Float = -0.347*tanh(corner*w*7.8)
        let a=14.3*(target-yaw)-7.58*turnVelocity
        turnVelocity=max(-0.378,min(0.378,turnVelocity+step*a))
        yaw+=turnVelocity*step
        let load=smooth(16,85,s.speed)
        let spring=1-exp(-step*3.13)
        reach+=(0.415*load-0.141*s.brake-reach)*spring
        rise+=(0.223*load+0.134*s.brake-rise)*spring
    }
    var eye:XYZ {
        let base=PitView.chase.eye
        let p=XYZ(0,0,-0.41)
        return p+simd_quatf(angle:yaw,axis:up).act(base+XYZ(0,rise,reach)-p)
    }
    var bearing:simd_quatf {
        let d=eye-XYZ(0,0,-0.55)
        return simd_quatf(angle:-atan2(d.x,d.z),axis:up)
    }
}
