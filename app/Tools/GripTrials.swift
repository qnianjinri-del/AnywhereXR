import Foundation
import simd

@main enum GripTrials {
    static func main() {
        var ok=0
        func require(_ v: Bool,_ label:String) {
            guard v else { fatalError(label) };ok+=1
        }
        for fps in [20,30,60,90,120] {
            for scale:Float in [0.68,0.85,1,1.24,1.45] {
                for rot:Float in [0,0.77,2.08,3.36,5.9] {
                    for hide in [-1,0,1,2,3] {
                        let d=1/Double(fps)
                        var t=0.0,g=GripFilter()
                        func feed(_ v:Float, count:Int, fingers:[Float]?=nil, tips:Bool=true) {
                            for i in 0..<count {
                                g.update(PalmFixture.shape(v+0.02*sin(Float(i*5)),scale:scale,angle:rot,fingers:fingers,hide:hide,tips:tips),at:t)
                                t+=d
                            }
                        }
                        feed(1,count:fps);require(!g.isClosed(t),"startup with resting fist")
                        feed(0.1,count:fps/3);require(g.armed,"open")
                        feed(0,count:fps/3,fingers:[1,0.11,0.1,0.20]);require(!g.isClosed(t),"pinching")
                        feed(0.40,count:fps/3);require(!g.isClosed(t),"relaxed")
                        if hide != 0 {
                            feed(0,count:fps/3,fingers:[0,1,1,1]);require(!g.isClosed(t),"point")
                        }
                        feed(0.96,count:fps/3,tips:false);require(g.isClosed(t),"grip flex with a hidden tip")
                        require(!g.isClosed(t+0.2),"stale")
                        g.update(nil,at:t)
                        feed(0.96,count:fps/3)
                        require(!g.isClosed(t),"rearm after dropout")
                        feed(0,count:fps/3)
                        feed(0.96,count:fps/3)
                        require(g.isClosed(t),"closed recovery")
                        feed(0,count:fps/3)
                        require(!g.isClosed(t),"release")
                    }
                }
            }
            var occlusion=GripFilter()
            for j in 0...fps {
                occlusion.update(PalmFixture.shape(j<fps/2 ? 0:1),at:Double(j)/Double(fps))
            }
            let partial=HandShape(arcs:[],wrist:.zero,palm:XYZ(0,-0.1,-0.40))
            occlusion.update(partial,at:1.044)
            require(occlusion.isClosed(1.045),"one short tip occlusion")
            occlusion.update(partial,at:1.081)
            require(!occlusion.isClosed(1.082),"occlusion budget did not extend itself")
            occlusion.update(PalmFixture.shape(1),at:1.091)
            require(!occlusion.isClosed(1.094),"rearm still needed")
            let ring=try! RacingCircuit(URL(fileURLWithPath:CommandLine.arguments[1]))
            var run=PitRun(circuit:ring)
            func step(_ n:Double,_ fist:Bool,swipe:Bool=false,bay:Bool=false) {
                for j in 0..<Int(n*Double(fps)) {
                    run.update(1/Float(fps),held:fist,swipe:swipe && j==0,atEngine:bay)
                }
            }
            step(0.42,true);require(run.wheel==0,"no closed hand on entry")
            step(0.3,false);step(0.87,true)
            let half=run.wheel
            step(1.0,false);require(run.wheel==half && half>0 && half<1,"freeze wheel")
            step(5,true);require(run.step == .complete && run.wheel==1 && run.car==1,"one grip one station")
            run.serviceBay(automatic:false)
            step(0.3,false);step(2.6,true)
            let more=run.car
            step(1.0,false);require(run.car==more && more>0 && more<1,"freeze all")
            step(4.6,true);require(run.step == .car && run.car==0,"fully open")
            step(0.6,false);step(6.28,true);require(run.step == .complete && run.car==1,"body landed")
            run.requestSeat()
            step(0.45,false);require(run.step == .helmet && run.rpm==0,"no early fire")
            step(0.5,false,swipe:true)
            step(5.8,false);require(run.step == .ignition && run.shutter==1 && run.running && run.rpm>3000,"ignition")
            step(1.9,true);require(run.rpm>4600 && run.drive.distance>0,"throttle")
            step(3.0,false);require(run.rpm<4200,"idle")
            run.leaveSeat();require(run.step == .complete && run.rpm==0 && run.visor==0,"unseat")
            require(run.pitOpen && run.shutter==1,"walkout keeps door open")
            step(0.3,false);step(1.21,true);require(run.step == .complete,"only the motor station")
            step(0.31,false);step(0.24,true,bay:true);step(0.25,false)
            require(run.step == .complete,"brief grip should not unlock panels")
            step(1.72,true,bay:true)
            let peak=run.car
            require(run.openingBay && run.step == .car && peak<1 && peak>0.5,"service position")
            step(0.36,false,bay:true)
            require(run.car==peak && !run.active,"pause inspection")
            step(5,true,bay:true)
            require(run.car==PitRun.servicePose && !run.openingBay && !run.active && run.wheel==1,"stop to inspect")
            run.requestSeat()
            require(!run.isInsideCar,"prevent seating with open shell")
            step(0.55,false);step(6.16,true,bay:true)
            require(run.step == .complete && !run.openingBay && run.shutter==1,"inspect, refit and keep pit open")
            run.serviceBay(automatic:true);step(6,false)
            require(run.car==PitRun.servicePose && !run.auto,"service switch")
            run.button();step(6.55,false)
            require(run.car==1 && !run.auto,"switch reassembly")
            run.requestSeat()
            require(run.shutter==1 && !run.running && run.visor==0,"reseat with gate open")
            require(!PitRun().pitOpen && PitRun().shutter==0,"fresh garage")
            require(run.fitting.beside && run.fitting.visible,"helmet starts beside car")
            step(1.14,false)
            require(run.fitting.beside && run.fitting.visible && run.visor==0,"don before visor")
            step(1.2,false)
            require(!run.fitting.beside && !run.fitting.visible && run.visor==0,"seated with visor open")
            run.leaveSeat();run.requestSeat()
            step(0.5,false)
            for _ in 0..<(fps/3) {run.update(1/Float(fps),held:false,partial:0.47)}
            step(0.42,false)
            require(!run.fitting.beside && run.visor<0.01 && run.step == .helmet,"withdrawn swipe keeps seat")
            var swipe=VisorSweep()
            func testSwipe(_ start:XYZ,_ end:XYZ,open:Bool=true,gap:Bool=false)->Bool {
                swipe.reset()
                for i in 0...fps {
                    let x=start+(end-start)*Float(i)/Float(fps)
                    if swipe.update(x,open:open,at: Double(i)/Double(fps)+(gap && i>fps/2 ? 0.24:0)) { return true }
                }
                return false
            }
            require(testSwipe(XYZ(0.11,0.098,-0.31),XYZ(0.075,-0.19,-0.33)),"downstroke")
            require(testSwipe(XYZ(0.092,-0.042,-0.43),XYZ(0.058,-0.238,-0.43)),"visible palm starts below the eye")
            require(testSwipe(XYZ(0.1,-0.12,-0.3),XYZ(0.1,-0.33,-0.3)),"chest height downward pull")
            require(!testSwipe(XYZ(0.1,-0.26,-0.3),XYZ(0.1,-0.33,-0.3)),"short wave")
            require(!testSwipe(XYZ(0.1,0.12,-0.05),XYZ(0.1,-0.25,-0.05)),"do not touch headset")
            require(!testSwipe(XYZ(0.2,0.08,-0.34),XYZ(-0.24,-0.13,-0.34)),"sideways")
            require(!testSwipe(XYZ(0,0.12,-0.3),XYZ(0,-0.038,-0.3),gap:true),"drop")
            require(!testSwipe(XYZ(0,0.12,-0.3),XYZ(0,-0.17,-0.3),open:false),"closed swipe")
        }
        print("PASS",ok,"checks incl 625 hand trajectories, transitions, pauses, visor and motor")
    }
}
