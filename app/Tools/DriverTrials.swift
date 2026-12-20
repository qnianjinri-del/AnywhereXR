import Foundation
import simd

/// Replay only synthetic local joint chains. Execute the same filters, wheel,
/// visor, transmission, vehicle and road code as the headset.
@main enum DriverTrials {
    static func main() throws {
        let ring=try RacingCircuit(URL(fileURLWithPath:CommandLine.arguments[1]))
        var checks = 0
        var failures = 0
        func check(_ condition: Bool, _ issue:@autoclosure ()->String) {
            checks+=1
            if !condition {
                if failures<12 {print("FAIL",issue())}
                failures+=1
            }
        }
        for hz in [24,30,60,90,120] {
            let dt=1/Float(hz)
            for side:Float in [-1,1] {
                var time = Double.zero
                var state=PitRun(circuit:ring)
                var hands=PitHands()
                let right=side>0
                let axis=XYZ(1,0,0),vertical=XYZ(0,0.957093,-0.289785)
                // A grip starts without a compulsory, fully extended palm.
                func feed(_ n:Double,_ curl:Float?,turn:Float=0,down:Float=0,entry:Bool=false) {
                    for _ in 0 ..< Int((n*Double(hz)).rounded()) {
                        time+=Double(dt)
                        let p = XYZ(side*0.145*cos(turn),-0.23-side*0.145*sin(turn)-down,-0.42)
                        let s=curl.map{PalmFixture.shape($0,palm:p,scale:0.89,angle:0.81)}
                        hands.update(right:right,sample:s,time:time,relative:p,
                                     readingVisor:state.step == .helmet,allowStart:entry)
                        let angle=hands.steering(time,rightAxis:axis,upAxis:vertical,enabled:state.step == .ignition)
                        state.update(dt,held:hands.grip(time),exposure:hands.engagement(time),swipe:hands.hasSweep(time),
                                     partial:hands.visor(at:time),turn:angle,sides:right ? 2:1)
                    }
                }
                feed(0.31,0.11)
                hands.reset()
                feed(0.77,0.90,entry:true)
                let part=state.wheel
                check(part>0.08 && part<0.50,"closed-start grip")
                feed(0.12,nil)
                check(state.wheel==part,"wheel moved without hand")
                feed(0.21,0.25)
                feed(2.5,0.80)
                check(state.step == .complete && state.wheel==1,"wheel failed \(side) \(hz)")
                feed(0.28,0.10)
                state.requestSeat()
                feed(2.24,0.18)
                check(state.step == .helmet && !state.fitting.beside,"ready for chest sweep")
                for j in 0 ..< hz {
                    feed(1/Double(hz),0.20,down:0.135*Float(j)/Float(hz))
                }
                feed(6.5,0.12)
                check(state.green && state.drive.stop,"downstroke and ignition")
                feed(0.53,0.85)
                feed(0.46,0.88,turn:side*0.78)
                let begin=state.drive
                check(begin.steer*side < -0.61 && begin.shaft*side < -0.16,"steer sign \(side) \(begin.steer) \(begin.shaft)")
                feed(0.68,0.92,turn:side*0.78)
                check(state.drive.at.p.x*side>0.085,"actual route must turn \(state.drive.at.p.x)")
                check(state.drive.speed>2 && state.gripSides == (right ? 2:1),"throttle")
                let speed=state.speed
                feed(1.0/Double(hz),0.05)
                check(state.drive.throttle==0 && state.drive.brake>0 && state.speed<speed,"immediate release \(hz)")
                feed(0.55,0.05)
                check(state.drive.stop && abs(state.steer)<0.04,"return to neutral")
                state.button()
                feed(1.32,0.10)
                check(state.auto && state.speed>1,"autopilot")
                feed(0.24,0.94)
                check(!state.auto && state.gripSides != 0,"grip takes over")
                feed(1.0/Double(hz),nil)
                check(state.drive.throttle==0 && state.gripSides==0,"lost hand must not supply throttle")
                feed(1.82,nil)
                check(state.drive.stop && state.drive.gear==0,"stop when tracking disappears")
            }
        }
        // Reproduce a dropped render frame immediately after the first
        // wheel movement. Stale data releases; a fresh curled sample resumes.
        for gap in [0.121,0.172,0.30,0.483] {
            var f=GripFilter()
            f.update(PalmFixture.shape(0.15),at:0)
            f.update(PalmFixture.shape(0.92),at:0.06)
            f.update(PalmFixture.shape(0.92),at:0.12)
            check(f.isClosed(0.12),"initial hold")
            check(!f.isClosed(0.12+gap),"cannot coast on old measurements")
            var open=f, lost=f
            f.update(PalmFixture.shape(0.89),at:0.12+gap)
            check(f.isClosed(0.12+gap),"missed reacquisition after stall")
            open.update(PalmFixture.shape(0.12),at:0.12+gap)
            check(!open.isClosed(0.12+gap),"false contact on palm")
            lost.update(nil,at:0.14)
            lost.update(PalmFixture.shape(0.89),at:0.12+gap)
            check(!lost.isClosed(0.12+gap),"loss must cancel grip")
        }
        for direction:Float in [-0.64,0,0.64] {
            var d=LapDrive()
            for i in 0..<135 {
                d.run(ring,dt:1/90,gas:true,turn:direction,comfort:false,manual:true)
                if i==0 {check(d.steer == -direction,"immediate wheel")}
            }
            print("input",direction,"wheel",d.steer,"rack",d.shaft,"position",d.at.p.x,d.at.p.z)
            check(direction==0 ? abs(d.at.p.x)<0.012 : d.at.p.x*direction>0.11,"steering at garage exit")
        }
        for hz in [24,60,90,120] {
            let dt:Float=1/Float(hz)
            for gentle in [false,true] {
                var car=LapDrive()
                var peaks=SIMD4<Float>.zero
                var n=0
                while car.lap<2 && n<(hz*610) {
                    let old=car
                    let intent:Float=sin(old.clock*0.817)*1.18
                    car.run(ring,dt:dt,gas:true,turn:intent,comfort:gentle,manual:true)
                    let track=ring.centre(car.distance)
                    let displacement=simd_length(car.at.p-old.at.p)
                    let yaw=acos(max(-1,min(1,simd_dot(old.at.forward,car.at.forward))))
                    let edge=abs(car.lateral)
                    let suspension=simd_reduce_max(simd_abs(car.wheelLift))
                    peaks=simd_max(peaks,SIMD4<Float>(displacement,yaw,edge,suspension))
                    check(finite3(car.at.p) && car.at.local.angle.isFinite,"nonfinite")
                    check(abs(car.steer+intent)<0.0001,"manual wheel overridden")
                    check(displacement<=dt*(old.speed*1.24+2.8),"unexpected jump \(displacement) at \(car.distance) speed \(car.speed) rate \(hz)")
                    check(yaw<dt*2.6+0.015,"yaw jump \(yaw) at \(car.distance)")
                    check(edge+1.25<track.halfWidth,"off-road at \(car.distance)")
                    check(suspension<0.06,"suspension \(suspension)")
                    n+=1
                }
                check(car.lap==2 && car.fastest>30,"lap failed")
                print("manual",hz,gentle,n,"frames, extrema",peaks)
            }
        }
        print("Driver integration",checks,"checks",failures,"failures")
        if failures>0 {exit(1)}
    }
}
