import Foundation
import simd

@main enum Verify {
    static func main() throws {
        let route=try RacingCircuit(URL(fileURLWithPath:CommandLine.arguments[1]))
        let opt=CommandLine.arguments[2]
        var errors=0, checks=0
        func verify(_ x:Bool,_ name:String) {
            checks+=1;if !x {if errors<10 {print("FAIL",name)};errors+=1}
        }
        var spans=[Float]()
        for hz in [20,24,30,60,90,96,120] {
            let dt:Float=1/Float(hz)
            for gentle in [false,true] {
                var run=PitRun(circuit:route)
                func sec(_ n:Float,_ fist:Bool=false) {
                    for _ in 0..<Int(n*Float(hz)) { run.update(dt,held:fist,slow:gentle) }
                }
                run.requestSeat()
                verify(!run.isInsideCar,"no seat until front left nut is fitted")
                sec(0.7);sec(4.1,true);sec(0.64)
                run.requestSeat();sec(0.45)
                run.update(dt,held:false,swipe:true,slow:gentle)
                sec(1.4);verify(run.visor==1 && run.step == .ignition,"latch")
                sec(5.24,true)
                verify(run.shutter==1 && !run.green && run.drive.distance==0,"red lamps")
                sec(0.8);verify(run.green && run.drive.distance==0,"no creep")
                run.button()
                var n=0,vmax:Float=0,minX:Float=10,maxX:Float = -10
                var seen=Set<Int>(),gates=Set<Int>()
                var log=""
                var zones=Set<Int>(),films=Set<Int>()
                var shutter=0
                while run.drive.lap<3 && n<hz*720 {
                    let a=run.drive
                    let bias:Float=a.lap==0 && !a.pit ? 0.72*sin(0.58*a.clock):0
                    run.update(dt,held:false,turn:bias,slow:gentle)
                    let b=run.drive
                    shutter=b.exposure(after:shutter)
                    films.insert(shutter)
                    verify(b.flap>=0 && b.flap<=1 && abs(b.flap-a.flap)<6.7*dt,"flap slew")
                    verify(b.flap==0 || (!gentle && !b.pit),"in-lane interlock")
                    if b.flap>a.flap {
                        let loc=route.location(a.distance)
                        // A frame can straddle the entry board. The drive samples
                        // at 90 Hz or faster, including 20 Hz presentation.
                        let end=route.location(b.distance)
                        let close=end>=loc && ((loc<420 && end>=310) || (loc<2206 && end>=2076))
                        verify(close,"board not crossed, start \(loc), end \(end)")
                        if b.flap>=0.99 {zones.insert(loc<1000 ? 0:1)}
                    }
                    if b.brake>0.15 {verify(b.flap<=a.flap,"close under braking")}
                    n+=1
                    if b.lap>0 {gates.insert(b.sector+b.lap*10)}
                    let distance=simd_distance(a.at.p,b.at.p)
                    let q=b.at.local
                    let turn=abs(simd_dot(a.at.local.vector,q.vector))
                    verify(finite3(b.at.p) && q.angle.isFinite && turn>0.994,"continuity at \(b.distance)")
                    verify(distance<=dt*(max(a.speed,b.speed)*1.15+2.7),"travel \(distance) @ \(b.speed)")
                    verify(abs(b.lateral)+1.19<b.at.halfWidth,"outside road")
                    verify(abs(b.at.forward.y)<0.12 && abs(simd_dot(b.at.forward,b.at.right))<0.001,"frame")
                    verify(abs(b.at.local.act(XYZ(0,0,-1)).x-b.at.forward.x)<0.0001,"heading")
                    verify(b.kph <= (gentle ? 102:321),"speed")
                    if b.distance<8.4 {verify(abs(b.at.p.x)<0.012,"inside frames")}
                    if b.distance<25 {verify(b.kph<19,"apron")}
                    if b.lap==0 {minX=min(minX,b.lateral);maxX=max(maxX,b.lateral)}
                    if hz==90 && !gentle && n%9==0 {
                        log += "\(b.clock)\t\(b.lap)\t\(b.distance)\t\(b.at.p.x)\t\(b.at.p.y)\t\(b.at.p.z)\t\(b.speed)\t\(b.gear)\t\(b.steer)\t\(run.rpm)\n"
                    }
                    seen.insert(b.gear)
                    vmax=max(vmax,b.speed)
                }
                verify(zones.count==(gentle ? 0:2),"both DRS straights")
                verify(films.count==(gentle ? 3:6),"all tread exposure levels")
                verify(run.drive.lap==3 && gates.count==7 && run.drive.fastest>47 && run.drive.fastest<230,"lap times")
                verify(minX < -1.4 && maxX>1.4,"steering response")
                verify((1...(gentle ? 1:7)).allSatisfy({seen.contains($0)}),"gears")
                if !gentle {spans.append(run.drive.fastest)}
                if !log.isEmpty {try log.write(toFile:opt,atomically:true,encoding:.utf8)}
                print("hz",hz,"reduced",gentle,"timed",run.drive.lap-1,"best",run.drive.fastest,"peak",vmax*3.6,"gears",seen.sorted(),"trim",minX,maxX)
                run.button();sec(5.5)
                verify(run.drive.stop && run.drive.gear==0,"coast to stop")
                sec(1.6,true)
                run.halt()
                verify(run.drive.stop && run.drive.gear==0 && !run.auto,"tracking loss")
                run.leaveSeat()
                verify(!run.isInsideCar && run.drive.distance==0,"back to crew")
            }
        }
        verify(spans.max()!-spans.min()!<0.43,"frame rate independent")
        print("Total",checks,"failures",errors)
        if errors>0 {exit(1)}
    }
}
