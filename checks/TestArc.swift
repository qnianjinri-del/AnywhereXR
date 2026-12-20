import Foundation
import simd

@main struct ArcTests {
    static func check(_ x:Bool,_ label:String) {
        if !x {FileHandle.standardError.write(Data(("FAILED "+label+"\n").utf8)); exit(4)}
    }
    static func flight(_ fps:Int,_ left:Bool,_ single:Bool,_ reduced:Bool,_ yaw:Float) {
        var f=ArcFlight(),watch=OrbitTips()
        let zero=XYZ(1.97,1.56,-0.91)
        let r=simd_quatf(angle:yaw,axis:up)
        let dt=1/Float(fps)
        var index=0
        func simulate(_ t:Float,_ hands:((Float)->(XYZ?,XYZ?))?=nil) {
            let count=Int(ceil(t/dt))
            for i in 1...count {
                let fraction=Float(i)/Float(count)
                let pair=hands?(fraction) ?? (nil,nil)
                index+=1
                let now=Double(index)/Double(fps)
                for right in [false,true] {
                    let p=right ? pair.1:pair.0
                    let gap:Float=p==nil ? 0.051:(i%3==0 ? 0.0259:0.017)
                    watch.update(right,gap:gap,point:zero+r.act(p ?? .zero),now:now)
                }
                let h=watch.pose(now,from:zero,orientation:r)
                f.tick(h,dt:dt,reduced:reduced)
            }
        }
        func one(_ p:XYZ)->(XYZ?,XYZ?) {left ? (p,nil):(nil,p)}
        func arrive(_ label:String){
            var t=0
            while f.moving && t<48*fps {f.tick(ArcGrip(),dt:dt,reduced:reduced);t+=1}
            check(!f.moving && !f.onPath,label)
        }
        func go(_ s:ArcStop) {
            f.advance(reduced:reduced)
            if !reduced {
                check(f.moving,"missing trip")
                simulate(0.76)
                f.advance(reduced:false)
                let eye=f.eye
                check(!f.moving && f.onPath,"pause")
                simulate(0.49)
                check(f.eye==eye,"drifting")
                f.advance(reduced:false)
            }
            arrive(s.rawValue)
            check(f.stop==s && simd_distance(f.eye,s.eye)<0.00003,"wrong stop")
        }
        f.move(to:.apex,reduced:reduced)
        check(f.stop == .bridge,"travel through a closed aperture")
        simulate(0.4)
        simulate(1.2) { f in
            let k=smooth(0.1,0.94,f)
            if single {return one(XYZ(left ? -0.15:0.15,-0.42+0.247*k,-0.42))}
            let a=0.08+0.157*k
            return (XYZ(-a,-0.23,-0.52),XYZ(a,-0.24,-0.51))
        }
        simulate(1.77)
        check(f.window==1 && f.ready,"window "+String(f.window))
        go(.rail)
        simulate(1.4) { t in one(XYZ(0.05,-0.16-0.178*smooth(0.12,0.96,t),-0.38)) }
        simulate(2.45)
        check(f.sun < -0.45,"time control")
        f.alternateSky()
        simulate(5.8)
        check(f.sun>0.45,"day")
        go(.lock)
        simulate(1.55)
        check(f.fine,"standby")
        simulate(1.43) { _ in one(XYZ(left ? -0.185:0.185,-0.36,-0.55)) }
        check(f.dockGoal==0 && !f.centered,"false capture")
        simulate(1.32) { t in
            let y=smooth(0,0.5,t)
            return one(XYZ((left ? -0.185:0.185)*(1-y),-0.36+0.2*y,-0.55))
        }
        check(f.dockGoal==1,"no capture")
        simulate(7.2)
        check(f.locked && f.signalAge>0,"unlock signal")
        f.undock()
        simulate(7.1)
        check(!f.engaged && !f.retracting,"release")
        f.advance(reduced:reduced)
        simulate(6.65)
        check(f.locked,"re-dock")
        go(.apex)
        simulate(2.4){t in one(XYZ(0.18*smooth(0.04,0.54,t),-0.2,-0.3-0.18*smooth(0.4,0.7,t)))}
        check(f.survey.line>2,"manual rail")
        let stop=f.eye
        simulate(0.36)
        check(!f.sliding && f.eye==stop,"rail release")
        f.nudge(5.9,5.1,reduced:reduced)
        arrive("nudge")
        f.nudge(50,50,reduced:reduced)
        arrive("edge")
        check(f.survey.line==34.5 && f.survey.approach==13.2,"rail clamp")
        go(.bridge)
        f.open(false)
        simulate(3.94)
        check(f.window==0 && f.lever==0,"close")
        f.open(true);simulate(0.94);f.advance(reduced:reduced)
        let w=f.window;simulate(0.25)
        check(w>0 && w<1 && f.window==w,"aperture pause")
    }
    static func contacts() {
        var w=OrbitTips()
        let r=simd_quatf(angle:0,axis:up)
        w.update(true,gap:0.021,point:XYZ(0,-0.2,-0.45),now:0.0)
        let a=w.pose(0.067,from:.zero,orientation:r)
        check(a.right != nil && a.left == nil,"right")
        w.update(true,gap:0.035,point:XYZ(0,-0.2,-0.45),now:0.077)
        check(w.pose(0.078,from:.zero,orientation:r).tag==a.tag,"chatter")
        check(w.pose(0.235,from:.zero,orientation:r).tag==0,"lost")
        w.update(true,gap:0.018,point:XYZ(0.1,-0.13,-0.49),now:0.516)
        let b=w.pose(0.529,from:.zero,orientation:r)
        check(b.tag != a.tag && b.tag != 0,"reacquire")
        w.update(true,gap:0.018,point:XYZ(.nan,0,0),now:0.530)
        check(w.pose(0.531,from:.zero,orientation:r).tag==0,"invalid hand")
        for n in 10...75 {
            var p=PinchPair()
            var pulses=0
            for i in 0..<206 {
                let gap:Float=(i>=2 && i<8) || (i>=2+n && i<9+n) ? 0.019:0.044
                if p.update(gap:gap,at:Double(i)*0.01){pulses+=1}
            }
            check(pulses==1,"two quick pinches")
        }
        var pair=PinchPair()
        for i in 0..<175 {check(!pair.update(gap:i==0 ? 0.045:0.016,at:Double(i)/74),"false double")}
    }
    static func routes(_ out:URL) throws {
        var points=[Float](),routes=0
        var peak:Float=0, near:Float=0,longest:Float=0,rate:Float=0
        func path(_ start:XYZ,_ end:XYZ,_ log:Bool=false) {
            let dist=simd_distance(start,end)
            var m=ArcMotion(start,end,dist>22 ? 14.8 : min(8.3,1.7+dist*0.647))
            var prev=start,last=start
            var n=0
            let dt:Float=1/90
            var local:Float=0
            while !m.done {
                m.tick(dt);let p=m.position
                let v=simd_distance(prev,p)/dt
                local=max(local,v)
                check(finite3(p) && v<7.0,"route speed \(v) \(prev) \(p)")
                if p.z > -5 {near=max(near,v)}
                peak=max(peak,v);prev=p
                if simd_distance(p,last)>0.069 || m.done || n==0 {
                    points += [p.x,p.y,p.z];last=p
                }
                if n%211==156 {
                    var reverse=ArcMotion(p,start,3)
                    for _ in 0...1 {
                        reverse.tick(dt)
                        check(simd_distance(p,reverse.position)<0.0004,"discontinuity")
                    }
                }
                n+=1
            }
            check(simd_distance(m.position,end)<0.0001,"endpoint")
            longest=max(longest,m.duration)
            if log {print(start,end,"duration",m.duration,"peak",local)}
            routes+=1
        }
        for a in ArcStop.allCases {for b in ArcStop.allCases where a != b {path(a.eye,b.eye,a.index+1==b.index || (a == .apex && b == .bridge))}}
        for i in 0...32 {
            for j in 0...12 {
                var rail=ArcSurvey()
                rail.step(-14.8+Float(i)/32*49.3,-5.8+Float(j)/12*19)
                let p=rail.eye
                for s in [ArcStop.bridge,.rail,.lock,.apex] {path(p,s.eye)}
                if j==12 || j==0 {
                    var returnTrip=ArcMotion(p,ArcStop.bridge.eye,14.8)
                    while !returnTrip.done {
                        returnTrip.tick(returnTrip.duration/9.91)
                        path(returnTrip.position,ArcStop.apex.eye)
                    }
                }
                let before=rail.eye
                rail.handle(XYZ(0.2,0,-0.18),1/90,reduced:false)
                rate=max(rate,simd_distance(before,rail.eye)*90)
            }
        }
        try points.withUnsafeBufferPointer{try Data(buffer:$0).write(to:out,options:.atomic)}
        print(routes,"paths",points.count/3,"samples","peak",peak,"m/s · near",near,"longest",longest,"manual start",rate)
    }
    static func visits(_ out:URL) throws {
        var local=[Float]()
        var total=0
        // Allow direct rerouting through the lifted corridor even while the ship is braking,
        // blooming, retracting its wings, idling, or still flying freely.
        for phase:Float in [0,0.94,2.54,4.9,6.18,9.243] {
            for interval:Float in [-3.0,-1,0,0.4,1.55,2.41,3.23,4.22,5.45,6.5,7.64,9.27,11,13] {
                for source in ArcStop.allCases {
                    for target in [ArcStop.apex,.bridge,.rail,.lock] where source != target {
                        var f=ArcFlight()
                        f.open(true,fast:true)
                        f.move(to:source,reduced:false,instant:true)
                        f.seconds=phase
                        let gap:Float=1/60
                        let f0=ArcGrip()
                        if source == .apex {f.survey.step(33.14,12.95);f.eye=f.survey.eye}
                        for _ in 0..<101 {f.tick(f0,dt:gap,reduced:false)}
                        if interval>=0 {f.dockGoal=1}
                        if interval == -3 {f.armX=0;f.armY=0.93}
                        for j in 0..<max(0,Int(interval/gap)) {
                            if j==381 {
                                if source == .lock {f.undock()}
                            }
                            f.tick(f0,dt:gap,reduced:false)
                        }
                        f.move(to:target,reduced:false)
                        while f.moving {
                            f.tick(f0,dt:gap,reduced:false)
                            if f.eye.z < -7 && f.eye.z > -26 {
                                let (p,q)=f.shipPose(reduced:false)
                                let s=q.inverse.act(f.eye-p)+ArcFlight.datum
                                local += [s.x,s.y,s.z,f.unfold,f.motor,f.dock]
                            }
                        }
                        total+=1
                    }
                }
            }
        }
        try local.withUnsafeBufferPointer{try Data(buffer:$0).write(to:out,options:.atomic)}
        print(total,"moving docking approaches",local.count/6,"observations")
    }
    static func palms(_ fps:Int,_ right:Bool,_ reduced:Bool,_ yaw:Float) {
        let spin=simd_quatf(angle:yaw,axis:up)
        let eye=XYZ(0.82,1.22,-0.85)
        let dt=1/Float(fps)
        let sign:Float=right ? 1:-1
        let base=XYZ(sign*0.141,-0.24,-0.41)
        let at=eye+spin.act(base)
        func offer(_ angle:Float=0,closed:Bool=false,pinch:Bool=false)->XYZ? {
            let r=spin*simd_quatf(angle:angle,axis:XYZ(0,0,1))
            let a=r.act(XYZ(0,0,-1)),b=r.act(XYZ(sign,0,0))
            let tip=at+0.093*a+0.027*b
            return ArcPalms.palm(right:right,wrist:at-0.05*a,index:at+0.021*a+0.027*b,
                middle:at+0.033*a,little:at+0.012*a-0.027*b,tip:tip,
                centerTip:at+(closed ? 0.028:0.103)*a,outerTip:at+0.083*a-0.024*b,
                thumb:pinch ? tip+up*0.022:at+0.069*b)
        }
        let point=offer(0.44)
        check(point != nil && offer(-0.63) != nil,"angled palm")
        check(offer(.pi)==nil && offer(1.35)==nil,"back of hand")
        check(offer(0,closed:true)==nil && offer(0,pinch:true)==nil,"fist and pinch")
        var p=ArcPalms()
        for i in 0...fps {
            let time=Double(i)/Double(fps)
            p.sample(point,right:right,at:time)
            let v=p.best(time,eye:eye,prefer:!right)
            if time<0.33 {check(v==nil,"flicker")}
            if time>0.34 {check(v?.1==right && v?.0==point,"palm side")}
        }
        check(p.best(1.10,eye:eye,prefer:nil) != nil,"brief drop")
        check(p.best(1.19,eye:eye,prefer:nil)==nil,"missing hand")
        check(p.best(1,eye:at,prefer:nil)==nil,"too close")
        var f=ArcFlight()
        var h=ArcGrip()
        h.offer=spin.inverse.act(point!-eye);h.offeredRight=right
        func step(_ input:ArcGrip,_ span:Float) {
            for _ in 0..<Int(ceil(span/dt)) {f.tick(input,dt:dt,reduced:reduced)}
        }
        f.open(true,fast:true)
        for stop in ArcStop.allCases {
            f.move(to:stop,reduced:reduced,instant:true);step(h,0.7)
            check(f.moon.showing == (stop == .apex),"palm on deck")
        }
        let start=f.eye
        check(abs(f.moon.radius-0.078)<1e-6,"lunar diameter")
        check(simd_distance(f.moon.center,h.offer!+up*0.149)<1e-4,"lunar offset")
        let zero=f.moon.twist
        var g=h
        for i in 0...fps {
            let t=Float(i)/Float(fps)
            g.tag=3
            let s=XYZ(-sign*(0.23-0.29*t),-0.267+0.104*t,-0.419)
            if right {g.left=s} else {g.right=s}
            f.tick(g,dt:dt,reduced:reduced)
            check(f.eye==start && !f.sliding,"rail dragged while spinning")
        }
        check(abs(f.moon.twist-zero)>2.34 && f.holdAction,"twist consumed")
        g.offer=nil;step(g,0.8)
        check(!f.moon.visible && f.moon.active && f.eye==start,"two-hand release lock")
        step(ArcGrip(),0.43);check(!f.moon.active,"tip release")
        step(h,0.59)
        f.advance(reduced:reduced)
        step(ArcGrip(),0.43) // Simulate reset and skeleton acquisition during UI cooldown.
        step(h,0.68)
        check(!f.moon.showing && f.stop == .apex,"auto reappeared")
        step(ArcGrip(),0.9);step(h,0.66);check(f.moon.showing,"rearm")
        step(ArcGrip(),1.18)
        f.moon.toggle();step(ArcGrip(),0.83)
        check(f.moon.visible && f.moon.manual,"accessible reveal")
        f.advance(reduced:reduced);step(ArcGrip(),0.6)
        check(!f.moon.visible && f.eye==start,"accessible hide")
    }
    // The second recorded run lost 0.33 s while acquiring the two pinches.
    // Preserve half-open stops, but finish a deliberate long pull even when
    // the last few centimetres were dropped or the hand releases are split.
    static func catches() {
        var count=0
        for fps in [24,30,48,60,90,96] {
            let dt:Float=1/Float(fps)
            for ratio:Float in [0.39,0.74,0.84,0.865,0.9406415,0.975,1] {
                for hands in 0...3 {
                    for stagger in [0,1,2] {
                        for reduced in [true,false] {
                            var f=ArcFlight()
                            func hand(_ x:Float)->ArcGrip {
                                let y:Float = hands<2 ? -0.23 : -0.36+0.218*x
                                let width:Float=hands<2 ? 0.086+(0.29*x/2):0.15
                                let l=XYZ(-width,y,-0.46),r=XYZ(width,y,-0.46)
                                return ArcGrip(tag:3,left:hands==3 ? nil:l,right:hands==2 ? nil:r)
                            }
                            for k in 0...fps {
                                var sample=hand(ratio*smooth(0.04,0.93,Float(k)*dt))
                                if hands==1 {sample.offer=nil;sample.tag=0x100000001}
                                f.tick(sample,dt:dt,reduced:reduced)
                            }
                            check(abs(f.window-ratio)<0.002,"premature latch")
                            if stagger>0 && hands<2 {
                                var sample=hand(ratio)
                                if stagger==1 {sample.left=nil;sample.tag=2}
                                else {sample.right=nil;sample.tag=1}
                                for _ in 0..<(fps/6) {f.tick(sample,dt:dt,reduced:reduced)}
                            }
                            for _ in 0..<(fps*3) {f.tick(ArcGrip(),dt:dt,reduced:reduced)}
                            if ratio<0.85 {
                                check(!f.ready && abs(f.window-ratio)<0.002,"unwanted end stop")
                            }else{
                                check(f.window==1 && f.ready,"short pull did not finish "+String(ratio))
                            }
                            count+=1
                        }
                    }
                }
            }
            var f=ArcFlight()
            f.open(true)
            while f.window<0.905 {f.tick(ArcGrip(),dt:dt,reduced:false)}
            f.advance(reduced:false)
            let pause=f.window
            for _ in 0...fps {f.tick(ArcGrip(),dt:dt,reduced:false)}
            check(f.window==pause && !f.ready,"pause near end stop must hold")
        }
        print(count,"aperture catch cases plus 6 near-open pauses passed")
    }
    static func optics() {
        var layer=ArcLight()
        var peak=0,frames=0,total:Double=0
        for reduced in [false,true] {
            for stop in ArcStop.allCases {
                var f=ArcFlight()
                f.open(true,fast:true)
                f.move(to:stop,reduced:reduced,instant:true)
                if stop == .apex {f.moon.toggle()}
                if stop == .lock {f.dockGoal=1}
                for i in 0...558 {
                    f.tick(ArcGrip(),dt:1/41,reduced:reduced)
                    if stop == .bridge {f.window=Float(i)/558;f.lever=f.window}
                    if stop == .apex {f.signalAge=Float(i)/41-1.42}
                    let t=ProcessInfo.processInfo.systemUptime
                    layer.frame(f,observer:f.eye+XYZ(0.046,0.0,-0.011),reduced:reduced)
                    total+=ProcessInfo.processInfo.systemUptime-t
                    check(layer.used<layer.sheet.count/4 && layer.sheet.valid(),"optical clipping or invalid positions")
                    frames+=1;peak=max(peak,layer.used)
                }
            }
        }
        print(frames,"layer frames,",peak,"of",layer.sheet.count/4,"quads, host mean",Int(total*1e6/Double(frames)),"µs")
    }
    static func main() throws {
        contacts()
        catches()
        optics()
        for fps in [24,30,48,60,90,96] {
            for right in [true,false] {for reduced in [true,false] {
                for yaw:Float in [0,0.97,1.64,-2.89] {palms(fps,right,reduced,yaw)}
            }}
        }
        print("96 lunar interaction scenarios passed")
        var n=0
        for fps in [24,30,48,60,90,96] {
            for a in [false,true] {for b in [false,true] {for c in [false,true] {
                for angle:Float in [0,1.9,-2.72] {flight(fps,a,b,c,angle);n+=1}
            }}}
        }
        print(n,"complete control scenarios passed")
        try visits(URL(fileURLWithPath:CommandLine.arguments[1]+".ship"))
        try routes(URL(fileURLWithPath:CommandLine.arguments[1]))
    }
}
