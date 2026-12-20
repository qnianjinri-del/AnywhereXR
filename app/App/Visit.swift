import Foundation
import Observation
import SwiftUI
import RealityKit
import QuartzCore
#if DEBUG && targetEnvironment(simulator)
import Metal
#endif
import ARKit
import simd

enum PassageMode: String, CaseIterable, Identifiable {
    case enter = "可步入", seated = "原地"
    var id: String { rawValue }
}
enum GardenPhase { case idle, ready, opening, beyond, inside }

@Observable @MainActor final class Visit {
    var route = NavigationMode.orbit
    private(set) var destination=PortOfCall.orbit
    @ObservationIgnored private var lastDestination:PortOfCall?
    @ObservationIgnored private var race=PitRun()
    private(set) var job=PitRun.Step.wheel
    private(set) var currentView=PitView.arrival
    private(set) var autoOn=false
    private(set) var engaged=false
    private(set) var nearSeat=false
    private(set) var canStudy=false
    private(set) var cutaway=false
    private(set) var closeUnit:DetailGroup?
    private(set) var detailOpen=false
    @ObservationIgnored private var savedStand:ServiceHands?
    private(set) var chaseAvailable=false
    private(set) var openingBay=false
    private(set) var pitOpen=false
    private(set) var tipVisible=false
    @ObservationIgnored private var stageTime:Double=0
    @ObservationIgnored private var nextTip:Double=0
    @ObservationIgnored private var enteredCarAt:XYZ?
    @ObservationIgnored private var chaseBase:ViewBase?
    @ObservationIgnored private var fittingBase:ViewBase?
    @ObservationIgnored private var boom=ChaseArm()
    @ObservationIgnored private var changedHead=false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var sampleTimer=0.0
    @ObservationIgnored private var pitTest=PitProbe()
    @ObservationIgnored private var benchTouch=StudyProbe()
    @ObservationIgnored private var cameraPath:PitCamera?
    @ObservationIgnored private var labPitch:Float=0
    @ObservationIgnored private var frameTrace=PitPerformance()
    #endif

    var isOrbit:Bool {destination == .orbit}
    @ObservationIgnored private var flight=ArcFlight()
    @ObservationIgnored private var arcEye=XYZ.zero
    @ObservationIgnored private var arcOrientation=simd_quatf(angle:0,axis:up)
    @ObservationIgnored private var arcLastAction = -10.0
    @ObservationIgnored private var arcLastHandle = -10.0
    private(set) var arcStop=ArcStop.bridge
    private(set) var arcHint="开启星窗"
    private(set) var arcMoving=false
    private(set) var arcReady=false
    private(set) var arcLight=false
    private(set) var arcMoored=false
    private(set) var arcMoon=false
    private(set) var arcCanClose=false
    private(set) var arcPaused=false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var arcTest:String?
    @ObservationIgnored private var arcTime:Double=0
    #endif
    private func board() {
        guard let stage else{return}
        arcEye=view.foot+up*view.eyeHeight
        arcOrientation=stage.courtyard.orientation
        flight=ArcFlight();arcLastAction = -10;arcLastHandle = -10
        #if DEBUG && targetEnvironment(simulator)
        arcTest=nil
        #endif
        stage.orbit?.sound.audible=audible
        stage.orbit?.sound.enabled=true
        plot()
    }
    private func plot() {
        guard let stage else{return}
        stage.courtyard.orientation=arcOrientation
        stage.courtyard.position=arcEye-arcOrientation.act(flight.eye)
        if arcStop != flight.stop {arcStop=flight.stop}
        if arcHint != flight.hint {arcHint=flight.hint}
        if arcMoon != flight.moon.showing {arcMoon=flight.moon.showing}
        if arcMoving != flight.moving {arcMoving=flight.moving}
        if arcReady != flight.ready {arcReady=flight.ready}
        if arcLight != flight.targetDay {arcLight=flight.targetDay}
        if arcCanClose != flight.closeCommand {arcCanClose=flight.closeCommand}
        if arcPaused != flight.onPath {arcPaused=flight.onPath}
        if arcMoored != flight.locked {arcMoored=flight.locked}
    }
    func arcAdvance() {
        let now=CACurrentMediaTime()
        guard isOrbit,phase == .inside,now-arcLastAction>0.345,
              flight.moving || now-arcLastHandle>0.18 else{return}
        arcLastAction=now
        flight.advance(reduced:reduceMotion)
        suppress(0.198)
        plot()
    }
    func arcTravel(_ goal:ArcStop) {
        guard isOrbit,phase == .inside,goal == .bridge || flight.ready else{return}
        if !compact {controls()}
        else {suppress(0.25)}
        flight.move(to:goal,reduced:reduceMotion)
        plot()
    }
    func arcCenter() {
        guard isOrbit,phase == .inside else{return}
        arcEye=view.foot+up*view.eyeHeight
        arcOrientation=view.yaw
        plot()
        if !compact {controls()}
    }
    func arcStep(_ x:Float,_ z:Float) {
        guard isOrbit,phase == .inside else{return}
        if !compact {controls()}
        flight.nudge(x,z,reduced:reduceMotion)
        plot()
    }
    func arcGlobe() {
        guard phase == .inside,isOrbit,flight.stop == .apex,!flight.moving,!flight.onPath else{return}
        if !compact {controls()} else {suppress(0.24)}
        flight.moon.toggle()
        plot()
    }
    func arcDay() {flight.alternateSky();suppress(0.281)}
    func arcShutter() {
        guard isOrbit else{return}
        flight.open(!flight.closeCommand)
        flight.timeOverride=nil
        if !compact {controls()}
    }
    func arcDeparture() {
        guard isOrbit,phase == .inside,flight.stop == .lock else{return}
        flight.undock()
        if !compact {controls()}
    }
    private func sail(_ now:Double,_ dt:Float,_ tracked:Bool)->Bool {
        guard phase == .inside,let station=stage?.orbit else{return false}
        #if DEBUG && targetEnvironment(simulator)
        if let step=arcTest {testHands(step,now)}
        #endif
        let live=tracked && now>pausedUntil && compact
        var hands=live ? attend.tips.pose(now,from:arcEye,orientation:arcOrientation):ArcGrip()
        if live,flight.stop == .apex,
           let (surface,r)=attend.palms.best(now,eye:view.foot+up*view.eyeHeight,prefer:flight.moon.side) {
            hands.offer=arcOrientation.inverse.act(surface-arcEye)
            hands.offeredRight=r
        }
        let prior=flight.window
        if tracked || !headSupported {
            flight.tick(hands,dt:dt,reduced:reduceMotion)
        }else{
            flight.release()
        }
        if hands.dual || flight.holdAction || (flight.handEngaged && abs(prior-flight.window)>0.004) {
            arcLastHandle=now
            attend.stopTransit()
        }
        plot()
        station.animate(flight,clock:now,reduced:reduceMotion)
        return true
    }
    #if DEBUG && targetEnvironment(simulator)
    private func testHands(_ action:String,_ now:Double) {
        let t=Float(now-arcTime)
        if action=="offerLeft" || action=="offerRight" {
            let side=action=="offerRight"
            let sign:Float=side ? 1:-1
            let turn=smooth(1.92,4.82,t)
            let deposit=smooth(0.68,2.23,t)
            let base=XYZ(sign*(0.208-0.189*deposit),-0.252+0.078*deposit,-0.372-0.07*deposit)
            let palm=arcEye+arcOrientation.act(base)
            let along=arcOrientation.act(XYZ(0,0,-1))
            let across=arcOrientation.act(XYZ(sign,0,0))
            let wrist=palm-along*0.053
            let index=palm+along*0.026+across*0.031
            let mid=palm+along*0.032
            let little=palm+along*0.013-across*0.031
            let offered=ArcPalms.palm(right:side,wrist:wrist,index:index,middle:mid,little:little,
                            tip:index+along*0.073,centerTip:mid+along*0.082,outerTip:little+along*0.071,
                            thumb:palm+0.078*across)
            if t<5.66 {attend.palms.sample(offered,right:side,at:now)}
            let handle=XYZ(sign*(-0.27+0.361*turn),-0.223+0.084*sin(turn*4.33),-0.419)
            let close:Float=(t>1.72 && t<5.02) ? 0.017:0.053
            attend.tips.update(!side,gap:close,point:arcEye+arcOrientation.act(handle),now:now)
            if t>6.39 {arcTest=nil;trace("hands complete lunar")}
            return
        }
        let factor=smooth(0.32,3.46,t)
        let gap:Float=t<0.14 || t>3.65 ? 0.054:0.016
        for r in [true,false] {
            let sign:Float=r ? 1:-1
            let p:XYZ
            if action=="timeBack" {
                p=XYZ(sign*(0.234-0.103*factor),-0.21,-0.47)
            } else if action=="eject" {
                if !r {continue}
                p=XYZ(0.167,-0.206,-0.29-0.213*factor)
            } else if action=="orbitLeft" {
                if r {continue}
                p=XYZ(-0.182,-0.362+0.252*factor,-0.47)
            } else if action=="twoHands" || action=="timeHands" {
                p=XYZ(sign*(0.09+0.157*factor),-0.21,-0.47)
            } else if action=="surveyTest" || action=="sailBack" {
                if !r {continue}
                let side:Float=action=="sailBack" ? -1:1
                let step=smooth(0.32,1.22,t)
                p=XYZ(0.17+0.182*step*side,-0.19,-0.33-0.164*step)
            } else if action=="grapple" {
                if !r {continue}
                p=XYZ(0.29*(1-factor),-0.09-factor*0.07,-0.43)
            } else {
                if !r {continue}
                p=XYZ(0.18,-0.36+factor*0.247,-0.42)
            }
            attend.tips.update(r,gap:gap,point:arcEye+arcOrientation.act(p),now:now)
        }
        if t>3.77 {arcTest=nil;trace("hands complete \(action) w=\(flight.window) d=\(flight.dockGoal)")}
    }
    private func orbitalQA(_ action:String,_ now:Double)->Bool {
        trace("command "+action)
        if action=="trigger" || action=="triggerLeft" {
            let r=action=="trigger"
            let p=view.world(XYZ(r ? 0.22:-0.22,view.eyeHeight-0.20,-0.461))
            Task {await attend.simulateTrigger(right:r,at:p)}
            return true
        }
        switch action {
        case "twoHands","oneHand","offerLeft","offerRight","timeHands","timeBack","eject","orbitLeft","grapple","surveyTest","sailBack":arcTime=now;arcTest=action
        case "arcGo":arcAdvance()
        case "arcMoon":arcGlobe()
        case "switchSky":arcDay()
        case "switchLid":arcShutter()
        case "arcNudge":arcStep(4.1,3.95)
        case "arcResetRail":arcStep(0,0)
        case "arcEntry":arcTravel(.bridge)
        case "arcOpenFast":flight.open(true,fast:true);flight.sun=0.096
        case "arcHalf":flight.window=0.536;flight.assist=nil
        case "arcClose":flight.open(false)
        case "arcDark":flight.timeOverride = -0.51;flight.sun = -0.51
        case "arcDay":flight.timeOverride=0.64;flight.sun=0.64
        case "arcDawn":flight.timeOverride=0.068;flight.sun=0.068
        case "arcBridge":flight.move(to:.bridge,reduced:false,instant:true)
        case "arcRail":flight.move(to:.rail,reduced:false,instant:true)
        case "arcLock":flight.move(to:.lock,reduced:false,instant:true)
        case "arcApex":flight.move(to:.apex,reduced:false,instant:true)
        case "arcArm":flight.dockGoal=1
        case "arcDepart":arcDeparture()
        case "arcReset":board()
        case "arcSave":stage?.chimes.saveTransit();stage?.orbit?.sound.save();trace("arc saved")
        case "arcReport":
            if let station=stage?.orbit {trace("surface "+station.shaderStatus)}
            trace("ARC \(flight.stop) sun=\(flight.sun) window=\(flight.window) eye=\(flight.eye) dock=\(flight.dock) unfold=\(flight.unfold) moon=\(flight.moon.amount) twist=\(flight.moon.twist) gpu=\((MTLCreateSystemDefaultDevice()?.currentAllocatedSize ?? 0)/1048576)")
        case "hide":badge?.components.set(OpacityComponent(opacity:0))
        case "show":badge?.components.set(OpacityComponent(opacity:1))
        default: return false
        }
        return true
    }
    #endif

    var isPit:Bool { destination == .paddock }
    var seated:Bool { job == .helmet || job == .ignition }
    func choose(_ option:NavigationMode, reload:Bool=false) async {
        guard !visible,!preparing,!pending else {return}
        if option==route && ready && !reload {return}
        route=option
        stage=nil; ready=false; progress=0
        await prepare()
    }
    private func beginPit(_ now:Double) {
        closeUnit=nil;savedStand=nil;detailOpen=false
        stage?.pit?.endDetail()
        race=PitRun(circuit:stage?.pit?.circuit)
        currentView = .arrival
        fittingBase=nil
        chaseBase=nil
        enteredCarAt=nil
        attend.pit.reset()
        attend.serviceHands=ServiceHands()
        attend.readingVisor=false
        stage?.pit?.sound=audible
        stageTime=now;nextTip=now+7.7;tipVisible=false
        nearSeat=false
        changedHead=false
        syncRace(now)
        #if DEBUG && targetEnvironment(simulator)
        pitTest=PitProbe()
        benchTouch=StudyProbe()
        cameraPath=nil
        #endif
    }
    private func syncRace(_ now:Double) {
        if job != race.step {
            job=race.step
            trace("stage \(job)")
            stageTime=now
            nextTip=now+7.7
            tipVisible=false
            badgeYaw=nil
        }
        if chaseAvailable != race.canChase {chaseAvailable=race.canChase}
        if canStudy != race.canStudy {canStudy=race.canStudy}
        if cutaway != race.sectionRequested {cutaway=race.sectionRequested}
        if openingBay != race.openingBay {openingBay=race.openingBay}
        if pitOpen != race.pitOpen { pitOpen=race.pitOpen }
        if autoOn != race.auto { autoOn=race.auto }
        if engaged != race.active { engaged=race.active }
        attend.readingVisor=race.step == .helmet && compact && now>skipUntil
        attend.allowStart=compact && phase == .inside && (race.step == .wheel || (race.step == .ignition && !race.green))
        let hint=(!gesturing || now>nextTip) && !race.active && race.step != .ignition
        if tipVisible != hint { tipVisible=hint }
    }
    func lookAt(_ stop:PitView) {
        guard isPit, phase == .inside, let stage, stop != .apron || race.pitOpen, stop != .cockpit || race.complete else {return}
        #if DEBUG && targetEnvironment(simulator)
        cameraPath=nil;labPitch=0
        #endif
        if stop == .chase && !race.canChase {return}
        if closeUnit != nil {finishDetail()}
        if stop != currentView && (stop == .chase || (currentView == .chase && stop == .cockpit)) {
            // Change the observer, never the car. Lap time, road pose, assist,
            // brake pressure and drivetrain survive the switch.
            stage.placeCar(stop,base:view)
            chaseBase = stop == .chase ? view:nil
            boom=ChaseArm()
            currentView=stop;compact=true;badgeYaw=nil;badgeFoot=nil
            enteredCarAt=view.foot+up*view.eyeHeight
            trace("camera "+stop.rawValue)
            return
        }
        if stop == .chase {return}
        chaseBase=nil
        if stop != currentView {attend.serviceHands=ServiceHands()}
        if stop != .engine {race.endStudy()}
        if stop == .cockpit {
            guard !race.isInsideCar else { return }
            race.requestSeat()
            // Lock steering to the seat, not to where the wearer looks.
            seatRight=view.yaw.act(XYZ(1,0,0))
            seatUp=view.yaw.act(XYZ(0,0.957093,-0.289785))
            enteredCarAt=view.foot+up*view.eyeHeight
        } else {
            race.leaveSeat()
            race.halt()
            enteredCarAt=nil
        }
        suppress(0.33)
        stage.placeCar(stop,base:view)
        fittingBase=(stop == .cockpit && !reduceMotion) ? view:nil
        if let base=fittingBase { stage.positionForFitting(base:base) }
        currentView=stop;compact=true;badgeYaw=nil;badgeFoot=nil
        syncRace(CACurrentMediaTime())
        trace("camera \(stop.rawValue)")
    }
    func serviceBay() {
        guard phase == .inside,isPit,race.step == .complete else {return}
        if currentView != .engine && currentView != .profile && currentView != .display && currentView != .arrival {lookAt(.arrival)}
        race.serviceBay(automatic:true)
        compact=true;badgeYaw=nil
        suppress(0.28)
        syncRace(CACurrentMediaTime())
    }
    // Inspection is only offered after the last assembly has stopped.
    // The full V6 retains its own table angle. A grip here cannot refit it.
    func examineUnit(_ id:DetailGroup) {
        guard isPit,phase == .inside,currentView == .engine,race.canStudy,let stage,let pit=stage.pit else {return}
        #if DEBUG && targetEnvironment(simulator)
        cameraPath=nil;labPitch=0
        #endif
        let aperture=closeUnit==nil ? 0:attend.serviceHands.opening
        if closeUnit==nil {
            savedStand=attend.serviceHands
            stage.placeCar(.engine,base:view)
        }
        race.halt()
        compact=true;badgeYaw=nil
        suppress(0.28)
        closeUnit=id;detailOpen=aperture>0.5
        attend.serviceHands=ServiceHands()
        attend.serviceHands.restDetail(open:aperture)
        pit.showDetail(id)
        pit.rotateDetail(attend.serviceHands)
        trace("detail "+id.rawValue)
    }
    func stepUnit(_ by:Int) {
        guard let closeUnit else {return}
        examineUnit(closeUnit.neighbour(by))
    }
    func separateUnit() {
        guard closeUnit != nil else {return}
        suppress(0.25)
        attend.serviceHands.detailButton(detailOpen ? 0:1)
        trace("detail toggle")
    }
    func finishDetail() {
        guard closeUnit != nil else {return}
        stage?.pit?.endDetail()
        closeUnit=nil;detailOpen=false
        attend.serviceHands=savedStand ?? ServiceHands()
        savedStand=nil
        race.halt()
        suppress(0.43)
        trace("detail back")
    }
    func cutawayMode() {
        guard phase == .inside,isPit,race.canStudy,currentView == .engine,closeUnit==nil else {return}
        race.sectionToggle()
        suppress(0.28)
        syncRace(CACurrentMediaTime())
        trace(race.sectionRequested ? "cutaway in":"cutaway out")
    }
    func operate() {
        guard isPit,phase == .inside,closeUnit==nil else {return}
        if race.step == .complete { lookAt(.cockpit);return }
        race.button()
        compact=true;badgeYaw=nil
        suppress(0.28)
        syncRace(CACurrentMediaTime())
    }
    func restartPit() {
        guard phase == .inside,let pit=stage?.pit else {return}
        suppress(0.41)
        pit.reset();pit.cross()
        beginPit(CACurrentMediaTime())
        stage?.placeCar(.arrival,base:view)
        compact=true;badgeYaw=nil
        trace("fresh pit")
    }
    private func service(now:Double, dt:Float, eye:XYZ, tracked:Bool, pose:simd_float4x4?) -> Bool {
        guard let stage, let pit=stage.pit else { return false }
        if phase != .inside {
            if phase == .opening || phase == .beyond {
                pit.pulse(race,clock:now,room:stage.courtyard,head:pose,reduced:reduceMotion)
            }
            return false
        }
        let enabled=now>skipUntil && compact && tracked
        #if DEBUG && targetEnvironment(simulator)
        if bench {
            cameraPath?.at(now,base:view,room:stage.courtyard)
            let notes=pitTest.apply(now,dt:dt,hands:&attend.pit,run:race)
            if let notes {trace(notes)}
            if let line=benchTouch.apply(now,dt:dt,into:&attend.serviceHands,axis:view.yaw.act(XYZ(1,0,0))) {trace(line)}
        }
        #endif
        if !tracked && changedHead {
            race.halt()
            attend.pit.reset()
        }
        changedHead=tracked
        let direction=attend.pit.steering(now,rightAxis:seatRight,upAxis:seatUp,
                                              enabled:enabled && race.step == .ignition)
        let hands=attend.pit
        let curl=enabled && hands.grip(now)
        let value:Float = enabled ? hands.engagement(now):0
        let local=stage.courtyard.orientation.inverse.act(eye-stage.courtyard.position)
        let inspecting=currentView == .engine && local.x>1.8 && abs(local.z-1.27)<1.6
        let detail=closeUnit != nil
        let mode:ServiceHands.Mode = detail ? .detail : currentView == .display ? .display :
            race.step == .complete ? .spread :
            (currentView == .engine && race.step == .car && !race.openingBay && race.car<0.46 ? .stand:.off)
        let tactile=attend.serviceHands.evaluate(mode,at:now,dt:dt,horizontal:view.yaw.act(XYZ(1,0,0)),
                                                 enabled:enabled && !curl && !race.active)
        if detail {
            let gesture=attend.serviceHands
            if tracked && (simd_distance(local,DetailRig.centre)<0.942 || simd_distance(local,PitView.engine.eye)>0.66) {
                finishDetail()
                pit.pulse(race,clock:now,room:stage.courtyard,head:pose,reduced:reduceMotion)
                return true
            }
            if detailOpen != (gesture.opening>0.5) {detailOpen=gesture.opening>0.5}
            pit.rotateDetail(gesture)
        } else {pit.standAngle=attend.serviceHands.angle}
        if tactile.open && !detail {serviceBay()}
        if !detail && compact && (tracked || !race.isInsideCar) {
            race.update(dt,held:curl,exposure:value,swipe:enabled && hands.hasSweep(now),
                        partial:enabled ? hands.visor(at:now):0,turn:direction,
                        sides:(hands.l.isClosed(now) ? 1:0) | (hands.r.isClosed(now) ? 2:0),
                        slow:reduceMotion,atEngine:inspecting)
        }
        if compact && race.justLanded {
            suppress(0.35)
            trace("latched \(race.wheel) \(race.car) \(race.visor)")
        }
        let accessible=race.step == .complete && abs(local.z)<1.14 && abs(local.x)<2.36
        if accessible != nearSeat {nearSeat=accessible}
        // Leaving a seated pose doesn't drag the cockpit with the viewer.
        if race.isInsideCar, let anchor=enteredCarAt, tracked, simd_distance(anchor,eye)>0.41 {
            lookAt(.profile)
        }
        if let base=fittingBase {
            if !race.isInsideCar || currentView != .cockpit { fittingBase=nil }
            else if race.fitting.beside && !reduceMotion { stage.positionForFitting(base:base) }
            else {
                stage.placeCar(.cockpit,base:base)
                fittingBase=nil
                #if DEBUG && targetEnvironment(simulator)
                if bench {cameraPath?.at(now,base:base,room:stage.courtyard)}
                #endif
            }
        }
        if currentView == .chase,let anchor=chaseBase {
            boom.advance(race.drive,dt:dt,reduced:reduceMotion)
            var rot=anchor.yaw
            #if DEBUG && targetEnvironment(simulator)
            rot=rot*simd_quatf(angle:labPitch,axis:XYZ(1,0,0))
            #endif
            rot=rot*boom.bearing
            stage.courtyard.orientation=rot
            stage.courtyard.position=anchor.foot+up*anchor.eyeHeight-rot.act(boom.eye)
        }
        syncRace(now)
        #if DEBUG && targetEnvironment(simulator)
        let beginPulse=CACurrentMediaTime()
        #endif
        pit.pulse(race,clock:now,room:stage.courtyard,head:pose,reduced:reduceMotion)
        #if DEBUG && targetEnvironment(simulator)
        if bench {
            let endPulse=CACurrentMediaTime()
            if endPulse-beginPulse>0.075 {trace("scene cost "+String(endPulse-beginPulse))}
            frameTrace.sample(dt:dt,now:now,run:race,marker:currentView)
            if now-sampleTimer>0.0163 && CommandLine.arguments.contains("--qa-pit") {
                sampleTimer=now
                let partIndex=closeUnit.flatMap {DetailGroup.allCases.firstIndex(of:$0)} ?? -1
                let motion=attend.serviceHands
                let extra="\t\(partIndex)\t\(motion.opening)\t\(motion.angle)\t\(motion.tilt)\t\(race.gripSides)\t\(race.drive.shaft)\t\(race.drive.headingError)"
                let line="\(Date().timeIntervalSince1970)\t\(race.step)\t\(race.wheel)\t\(race.car)\t\(race.visor)\t\(race.fireTime)\t\(race.rpm)\t\(race.steer)\t\(race.active)\t\(race.auto)\t\(race.drive.distance)\t\(race.speed)\t\(race.gear)\t\(race.drive.lap)\t\(race.drive.sector)\t\(race.inSeat)\t\(race.drive.throttle)\t\(race.drive.brake)\t\(race.drive.shiftHold)\t\(race.section)\t\(race.angle)\t\(currentView.rawValue)\t\(cameraPath?.path ?? "-")\t\(race.drive.lateral)\t\(race.drive.at.p.x)\t\(race.drive.at.p.z)\t\(boom.yaw)\t\(race.drive.flap)\t\(pit.standAngle)\t\(race.drive.lapTime)\t\(race.drive.previous)\t\(race.drive.fastest)\t\(race.drive.odometer)\(extra)\n"
                frameTrace.event(line)
                if now-lastTelemetry>0.08 {
                    lastTelemetry=now
                    lab.sample(line)
                }
            }
        }
        #endif
        return currentView == .engine || currentView == .display || tactile.busy || race.isInsideCar || race.active || curl || value>0.08 || race.latchTime>0
    }

    var mode = PassageMode.seated
    var useHands = true
    var audible = true
    var progress = 0.0
    var ready = false
    var preparing = false
    var visible = false
    var pending = false
    var message: String?
    var phase = GardenPhase.idle
    var walkReady = false
    var gesturing = false
    var denied = false
    var compact = true
    var point = Vantage.axis
    var reduceMotion = false
    var reflowing = false
    var active = true
    var keepFinder = false
    var beat=Restoration.Beat.fallen
    var apart=false
    var automaticStep=false
    @ObservationIgnored private var story=Restoration()
    @ObservationIgnored private var study=Study()
    @ObservationIgnored private var pickedAt:Double?
    @ObservationIgnored private var pickedDistance:Float=0
    @ObservationIgnored private var pickLift:Float=0
    @ObservationIgnored private var shiftStarted=false
    @ObservationIgnored private var liftedOnce=false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var probe:String?
    @ObservationIgnored private var probedAt = 0.0
    #endif
    @ObservationIgnored private var passage = WalkDrive()
    @ObservationIgnored private var pausedUntil: Double = 0
    @ObservationIgnored private var initialPose = simd_quatf(angle:0,axis:up)
    @ObservationIgnored private var lastForward = XYZ(0,0,-1)
    @ObservationIgnored private var traceWalking = false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var qaHold = false
    @ObservationIgnored private var qaUntil: Double = 0
    @ObservationIgnored private var qaFrozen: Float?
    #endif
    @ObservationIgnored var stage: FountainStage?
    @ObservationIgnored private let attend = Attend()
    @ObservationIgnored private let driver = DisplayPulse()
    @ObservationIgnored private lazy var head = AnchorEntity(.head,trackingMode:.continuous)
    @ObservationIgnored private var badge: Entity?
    @ObservationIgnored private var door: WaterDoor?
    @ObservationIgnored private var sense = Threshold()
    @ObservationIgnored private var lit: Double = 0
    @ObservationIgnored private var entryQueued=false
    @ObservationIgnored private var seatRight=XYZ(1,0,0)
    @ObservationIgnored private var seatUp=up
    @ObservationIgnored private var started: Double = 0
    @ObservationIgnored private var last: Double = 0
    @ObservationIgnored private var skipUntil: Double = 0
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var lastTelemetry:Double=0
    @ObservationIgnored private let lab=LabChannel()
    #endif
    @ObservationIgnored private var firstWater: Double = 0
    @ObservationIgnored private var smoothEmitter = XYZ.zero
    @ObservationIgnored private var emitOrigin = XYZ.zero
    @ObservationIgnored private var view = ViewBase(eye:XYZ(0,1.6,0),look:XYZ(0,0,-1))
    @ObservationIgnored private var lastEye: XYZ?
    @ObservationIgnored private var badgeYaw: simd_quatf?
    @ObservationIgnored private var badgeFoot: XYZ?
    @ObservationIgnored private var sessionNumber = 0
    @ObservationIgnored private var qaStep = 0

    var headSupported: Bool { WorldTrackingProvider.isSupported }
    var fingersSupported: Bool { HandTrackingProvider.isSupported }
    var bench: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return CommandLine.arguments.contains { $0.hasPrefix("--qa-") }
        #else
        return false
        #endif
    }
    func prepare() async {
        if ready || preparing { return }
        let required = ["Finder.wtr", "Return.wrg", "Pit/Pit.bin", "Orbit/Pit.bin", "Orbit/Strata.msl"]
        if !required.allSatisfy({FileManager.default.fileExists(atPath:Art.file($0).path)}) {
            message = "请先在 Mac 的工程目录运行 Prepare.command，补齐三站资源后重新构建。"
            return
        }
        destination=route.choose(after:lastDestination)
        trace("preparing "+destination.code)
        preparing = true; progress = 0; message = nil
        let build = FountainStage()
        do {
            try await build.load(destination) { [weak self] n in
                self?.progress = n
                self?.trace("loaded " + String(Int(n*100)))
            }
            stage = build
            #if DEBUG && targetEnvironment(simulator)
            if let pit=build.pit,let gpu=MTLCreateSystemDefaultDevice() {
                trace("surface blocks \(pit.importedBlocks) device MB \(gpu.currentAllocatedSize/1048576)")
            }
            #endif
            ready = true
        } catch {
            message = error.localizedDescription
            trace("load error " + error.localizedDescription)
        }
        preparing = false
    }
    func attach(_ content: inout RealityViewContent, panel: Entity?) {
        guard let stage else { return }
        trace(panel == nil ? "no panel" : "attach")
        content.add(stage.root)
        content.add(head)
        badge = panel
        if let panel {
            panel.isEnabled = false
            stage.root.addChild(panel)
        }
    }
    func begin() async {
        guard let stage, phase == .idle else { return }
        trace("request")
        sessionNumber += 1
        let run = sessionNumber
        visible = true
        stage.reset()
        attend.inPaddock=isPit;attend.inOrbit=isOrbit
        entryQueued=false; attend.holdingEmitter=true; attend.allowStart=false
        if isPit { beginPit(CACurrentMediaTime()) }
        resetStory()
        compact = true
        active = true; passage.stop()
        stage.chimes.on = audible
        attend.contact = { [weak self] p,t in self?.receive(p,t) }
        await attend.begin(useHands:useHands)
        guard visible, run == sessionNumber, !Task.isCancelled else { return }
        denied = attend.handFailure
        gesturing = attend.handAccess
        started = CACurrentMediaTime()
        skipUntil = started+0.225; pausedUntil = skipUntil
        last = 0
        phase = .ready
        qaStep = 0
        #if DEBUG && targetEnvironment(simulator)
        frameTrace.reset()
        #endif
        driver.start { [weak self] now in self?.tick(now) }
        trace("ready")
    }
    func finish() {
        sessionNumber += 1
        driver.stop()
        attend.contact = nil
        attend.end()
        passage.stop()
        stage?.reset()
        resetStory()
        badge?.removeFromParent(); badge = nil
        stage?.root.removeFromParent()
        head.removeFromParent()
        door = nil
        lastEye = nil
        if route == .explore { stage=nil;ready=false }
        attend.inPaddock=false;attend.inOrbit=false
        attend.readingVisor=false
        #if DEBUG && targetEnvironment(simulator)
        frameTrace.save()
        #endif
        badgeFoot = nil; badgeYaw = nil
        smoothEmitter = .zero
        sense.invalidate()
        compact = true; walkReady = false; visible = false; pending = false
        gesturing = false; reflowing = false; phase = .idle; point = .axis
    }
    func suspend(_ suspended: Bool) {
        active = !suspended
        if isOrbit {stage?.orbit?.sound.enabled = !suspended && phase == .inside}
        if isOrbit && suspended {flight.pause();flight.release()}
        if isPit && suspended {race.halt();stage?.pit?.suspend()}
        stage?.chimes.shift(false,at:.zero)
        cancelPick(); story.drop(); study.end()
        passage.stop()
        sense.invalidate()
        suppress(0.4)
    }
    func suppress(_ interval: Double = 0.5) {
        entryQueued=false
        attend.clear()
        passage.stop()
        let t=CACurrentMediaTime()+interval
        skipUntil = max(skipUntil,t)
        pausedUntil = max(pausedUntil,t)
    }
    func controls() {
        if isOrbit {flight.pause();flight.release()}
        if isPit {race.halt();syncRace(CACurrentMediaTime())}
        cancelPick(); story.drop(); study.end()
        suppress()
        compact.toggle()
        badgeYaw = nil
    }
    func receive(_ p: XYZ, _ now: Double) {
        guard active, compact else {return}
        if phase == .opening && now-lit >= 0.51 {entryQueued=true;return}
        guard now>skipUntil else {return}
        if phase == .ready { project(from:p) }
        else if phase == .beyond { enterHere() }
        else if phase == .inside && isOrbit {arcAdvance()}
        else if phase == .inside && isPit && job == .complete { lookAt(.cockpit) }
    }
    func project(from origin: XYZ? = nil) {
        guard let stage, phase == .ready else { return }
        let now = CACurrentMediaTime()
        let gate = WaterDoor(base:view)
        door = gate
        sense.invalidate()
        lit = now; skipUntil = now + 0.88; entryQueued=false
        firstWater = now-3.56
        emitOrigin = stage.wrist.isEnabled ? stage.lamp : (origin ?? view.world(XYZ(0.27,view.eyeHeight-0.21,-0.47)))
        compact = true
        passage.stop()
        pausedUntil = now + 0.92
        stage.appear(gate)
        stage.chimes.cue("Open",emitOrigin)
        if destination == .garden { stage.chimes.flow(garden:stage.courtyard,door:gate.center) }
        phase = .opening
        badgeYaw = nil
        trace("opening")
    }
    func enterHere() {
        guard phase == .beyond else { return }
        suppress(0.22)
        cross(physical:false)
    }
    private func cross(physical: Bool) {
        guard let stage else { return }
        entryQueued=false;attend.holdingEmitter=false
        stage.reveal(eye:view.foot+up*view.eyeHeight)
        stage.chimes.cue("Enter",view.world(XYZ(0,view.eyeHeight,-0.8)))
        lastDestination=destination
        if isOrbit {
            board()
            suppress(0.32)
        } else if isPit {
            beginPit(CACurrentMediaTime())
            suppress(0.22)
        } else {stage.chimes.flow(garden:stage.courtyard)}
        sense.invalidate()
        badgeYaw = nil
        phase = .inside
        attend.garden.reset()
        point = .axis
        compact = true
        trace(physical ? "crossed" : "inside")
    }
    func move(to marker: Vantage) {
        guard destination == .garden, let stage, phase == .inside else { return }
        guard marker != .pier || story.finished else { return }
        guard marker != .quarry || !story.finished else { return }
        cancelPick(); story.drop(); study=Study(); apart=false
        suppress()
        compact = true
        stage.position(marker,base:view)
        stage.chimes.pan(garden:stage.courtyard,door:nil)
        point = marker
        badgeYaw = nil
        trace("vantage " + marker.rawValue)
    }
    func clearDoor() {
        guard let stage else { return }
        stage.reset()
        if isPit { beginPit(CACurrentMediaTime()) }
        resetStory()
        door = nil
        entryQueued=false;attend.holdingEmitter=true;attend.allowStart=false
        skipUntil = CACurrentMediaTime()+0.34
        attend.clear(); sense.invalidate(); passage.stop()
        compact = true; reflowing = false
        badgeYaw = nil
        phase = .ready
        trace("reset")
    }
    func toggleSound() {
        audible.toggle()
        guard let stage else { return }
        stage.chimes.on = audible
        stage.pit?.sound=audible
        stage.orbit?.sound.audible=audible
        if !audible { stage.chimes.stop() }
        else if isPit || isOrbit { return }
        else if phase == .inside { stage.chimes.flow(garden:stage.courtyard) }
        else if phase == .beyond { stage.chimes.flow(garden:stage.courtyard,door:door?.center) }
    }
    func replay() {
        guard phase == .inside && story.finished && !reflowing else { return }
        firstWater = CACurrentMediaTime()+0.35
        reflowing = true
        if let stage { stage.chimes.cue("Enter",stage.courtyard.position+up*2) }
    }
    private func resetStory() {
        story=Restoration(); study=Study()
        beat = .fallen; apart=false; automaticStep=false; liftedOnce=false
        pickedAt=nil; shiftStarted=false
        attend.garden.reset()
        #if DEBUG && targetEnvironment(simulator)
        probe=nil
        #endif
    }
    func newGarden() {
        guard destination == .garden, phase == .inside, let stage else { return }
        if point.fixedLookout { move(to:.axis) }
        resetStory(); suppress(); compact=true; badgeYaw=nil
        stage.chimes.dry()
        stage.chimes.flow(garden:stage.courtyard)
        reflowing=false
        trace("rewind")
    }
    /// The optional button also works without granting access to joint data.
    func alternate() {
        guard destination == .garden, phase == .inside, let stage else { return }
        if point == .pier && story.finished {
            let removing = !study.apart
            study.toggle()
            if removing { stage.chimes.cue("Lift",stage.sculpture) }
        } else if story.finished {
            move(to:.pier)
        } else if automaticStep {
            story.stopAuto(); automaticStep=false
        } else if story.canLift || story.canSpread {
            story.alternate(); automaticStep=true
        }
        compact=true; badgeYaw=nil
        suppress(0.28)
    }
    private func owns(_ hit:Entity) -> Bool {
        guard active,compact,phase == .inside,let ref=stage?.selection else { return false }
        var candidate:Entity?=hit
        while let e=candidate {
            if e===ref { return true }
            candidate=e.parent
        }
        return false
    }
    func pick(_ entity:Entity, displacement:XYZ, ended:Bool) {
        guard owns(entity),finite3(displacement) else { return }
        let t=CACurrentMediaTime()
        let offset=view.yaw.inverse.act(displacement)
        if pickedAt==nil {
            guard !ended, t>pausedUntil, story.canLift || (point == .pier && story.finished) else { return }
            pickedAt=t; pickedDistance=0; pickLift=story.liftTarget
            passage.stop(); attend.stopWalk()
        }
        pickedDistance=max(pickedDistance,simd_length(offset))
        // On headsets with hand permission, the joint solver owns long drags.
        // Indirect pointing alone remains usable when permission is absent.
        if !gesturing && !ended {
            if story.canLift {
                let extent=max(0,offset.y-offset.z*0.18)
                if extent>0.012 { story.liftByHand(pickLift + extent/0.365) }
            } else if point == .pier && story.finished && pickedDistance>0.018 {
                study.drag(offset*0.49)
            }
        }
        if ended {
            if let began=pickedAt,t-began < 0.32 && pickedDistance < 0.026 && !study.held && story.liftTarget==pickLift {
                alternate()
            } else if !gesturing {
                study.end();story.drop()
            }
            pickedAt=nil
        }
    }
    func cancelPick() {
        guard pickedAt != nil else { return }
        pickedAt=nil
        if !gesturing { study.end();story.drop() }
    }
    private func respond(_ gesture:GardenHands.Action) -> Bool {
        switch gesture {
        case .free: return false
        case .block: break
        case .lift(let u): story.liftByHand(u)
        case .spread(let u): story.sweep(u)
        case .inspect(let d):
            if !study.apart && !study.held,let stage { stage.chimes.cue("Lift",stage.sculpture) }
            study.drag(d)
        case .release:
            story.drop()
            study.end()
        }
        passage.stop(); attend.stopWalk()
        return true
    }
    private func workshop(now: Double,dt: Float,eye:XYZ,canFollow:Bool) -> Bool {
        guard let stage, phase == .inside else { return false }
        let prior=story
        let start=study.withdrawn
        var ownsGesture=false
        if compact && canFollow && now>pausedUntil {
            #if DEBUG && targetEnvironment(simulator)
            if probe != nil { driveProbe(now) }
            #endif
            let input=attend.garden.read(now,yaw:view.yaw,story:story,inspect:point == .pier)
            ownsGesture = respond(input) || (!story.finished && attend.garden.preparing(now))
        }
        if !liftedOnce && story.liftTarget>0.028 {
            liftedOnce=true
            stage.chimes.cue("Lift",stage.sculpture)
        }
        story.advance(dt,reduced:reduceMotion)
        study.update(dt,reduced:reduceMotion)
        if automaticStep && !story.moving { automaticStep=false }
        if apart != study.apart { apart=study.apart; trace(apart ? "unseated":"docking") }
        if beat != story.beat {
            beat=story.beat
            trace("garden step \(beat.rawValue)")
        }
        if prior.lift<1 && story.lift>=1 || start>0 && study.withdrawn==0 {
            stage.chimes.cue("Seat",stage.seat)
            trace("stone seated")
        }
        if story.finished && !prior.finished {
            firstWater=now
            trace("colour complete, fountain")
        }
        let moving=abs(story.fraction-prior.fraction)>0.00001
        if moving != shiftStarted {
            shiftStarted=moving
            trace((moving ? "spread ":"paused ") + String(story.fraction))
        }
        stage.chimes.shift(moving,at:stage.courtyard.position+up*2)
        stage.chimes.progress(from:prior,to:story,garden:stage.courtyard)
        let target = (story.canLift || (story.finished && point == .pier)) && compact
        if !target { pickedAt=nil }
        stage.workshop(book:story,inspection:study,viewer:eye,elapsed:Float(now-started),
                       reduced:reduceMotion,access:target)
        return ownsGesture || pickedAt != nil || point.fixedLookout || automaticStep
    }
    private func tick(_ now: Double) {
        guard let stage else { return }
        let interval = Float(max(0,now-last))
        let dt = min(0.1, interval)
        last = now
        if !active { passage.stop(); sense.invalidate(); return }
        if interval>0.115 && lastEye != nil {
            // Invalidating locomotion after a long frame must not erase
            // fresh joint measurements received independently by ARKit.
            // GardenHands releases stale contacts using their own timestamps.
            passage.stop(); attend.stopWalk(); sense.invalidate()
            #if DEBUG && targetEnvironment(simulator)
            if bench { trace("display interval \(interval) \(race.step) w=\(race.wheel) c=\(race.car) v=\(race.visor) d=\(race.drive.distance)") }
            #endif
        }
        let live = attend.head(now)
        let tracked = live != nil
        if tracked != walkReady { walkReady = tracked }
        if let pose = live {
            let h = XYZ(pose.sight.x,0,pose.sight.z)
            if simd_length(h)>0.28 { lastForward=unit(h) }
            view = ViewBase(eye:pose.point,look:lastForward)
            lastEye = pose.point
        } else if !headSupported || lastEye == nil {
            let fallback = head.transformMatrix(relativeTo:nil)
            if head.isAnchored, simd_length(fallback.point)>0.04 {
                view = ViewBase(eye:fallback.point,look:fallback.sight)
            } else {
                view = ViewBase(eye:XYZ(0,1.60,0),look:XYZ(0,0,-1))
            }
        }
        let eye = view.foot + up*view.eyeHeight
        var age = Float(now-lit)
        var held = attend.walking(now)
        var canFollow = tracked
        #if DEBUG && targetEnvironment(simulator)
        if bench {
            held = qaHold && now <= qaUntil
            canFollow = true
            if let qaFrozen { age=qaFrozen }
        }
        #endif
        if phase == .ready || phase == .opening || phase == .beyond || (phase == .inside && keepFinder) {
            let palm = attend.palm(now)
            let sign: Float = attend.isRight ? 1 : -1
            let stow = phase == .beyond || phase == .inside
            let rest = XYZ((stow ? 0.32 : 0.235)*sign,view.eyeHeight-(stow ? 0.30 : 0.165),-0.555)
            var target = palm ?? view.world(rest)
            // Maintain the readable rear three-quarter angle, including when the hand is lowered.
            if simd_distance(target,eye) < 0.308 {
                target = eye + unit(target-eye,fallback:view.yaw.act(XYZ(0,-0.35,-0.94)))*0.308
            }
            let recoil = phase == .opening && !reduceMotion ? 0.091*max(0,sin(sat(age*3.55)*Float.pi)) : 0
            let headDir = view.yaw.act(XYZ(0,0,-1))
            let relative = view.yaw.inverse.act(target-eye)
            let aimYaw = min(0.70,max(-0.70,0.133*sign + atan2(relative.x,1.11)))
            let aim = view.yaw * simd_quatf(angle:aimYaw,axis:up) * simd_quatf(angle:recoil-0.075,axis:XYZ(1,0,0))
            if !stage.wrist.isEnabled { smoothEmitter = target; initialPose = aim }
            let gain: Float = 1-exp(-dt*(palm == nil ? 9 : 29))
            smoothEmitter += (target-smoothEmitter)*gain
            initialPose = simd_slerp(initialPose,aim,gain)
            stage.wrist.isEnabled = true
            stage.wrist.position = smoothEmitter - headDir*(recoil*0.22)
            stage.wrist.orientation = initialPose
            stage.wrist.scale = XYZ(repeating:1.0)
            stage.charge(Float(now-started),opening:phase == .opening ? age : nil,reduced:reduceMotion,
                         primed:(phase == .ready || phase == .beyond) && attend.primed(now))
        } else { stage.wrist.isEnabled = false }

        if phase == .opening && age >= 0.91 {
            phase = .beyond
            trace("beyond")
            if entryQueued && active && compact {enterHere()}
        }
        let forward=view.yaw.act(XYZ(0,0,-1))
        let fallbackHead=head.transformMatrix(relativeTo:nil)
        var look:simd_float4x4?=live ?? (head.isAnchored ? fallbackHead:nil)
        #if targetEnvironment(simulator)
        if look == nil {
            var virtualHead=simd_float4x4(view.yaw)
            virtualHead.columns.3=SIMD4(eye,1)
            look=virtualHead
        }
        #endif
        let handling=isOrbit ? sail(now,dt,canFollow) : isPit ? service(now:now,dt:dt,eye:eye,tracked:canFollow,pose:look) :
            workshop(now:now,dt:dt,eye:eye,canFollow:canFollow)
        let attempt = held && !handling && compact && now>pausedUntil && canFollow && (phase == .beyond || phase == .inside)
        let step = passage.integrate(held:attempt,dt:interval,reduced:reduceMotion)
        if !canFollow {
            sense.invalidate(); attend.clear(); passage.stop()
            if gesturing { study.end(); story.drop(); cancelPick() }
        }
        if step>0 {
            if let portal=door, phase == .beyond, let stride=portal.stride(at:eye,forward:forward,distance:step) {
                door=stride.door
                stage.doorway.position=stride.door.center
                stage.courtyard.position+=stride.offset
                if stride.enters {
                    cross(physical:true)
                } else {
                    stage.chimes.pan(garden:stage.courtyard,door:stride.door.center)
                }
            } else if phase == .inside && !isOrbit {
                let garden = stage.courtyard
                let local = garden.orientation.inverse.act(eye-garden.position)
                let heading=garden.orientation.inverse.act(forward)
                let delta = isPit ? PitAisle.permitted(at:local,heading:heading,step:step,run:race) :
                    stage.paths.permitted(at:local,heading:heading,step:step)
                garden.position-=garden.orientation.act(delta)
                stage.chimes.pan(garden:garden,door:nil)
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        if traceWalking != (step>0) {
            traceWalking=step>0
            trace((traceWalking ? "walking " : "stopped ") + String(stage.courtyard.position.z))
        }
        #endif
        if let door, phase == .opening || phase == .beyond {
            stage.behind(door,elapsed:age,now:now,emit:emitOrigin,reduced:reduceMotion,distance:door.local(eye).z)
            if phase == .beyond && (mode == .enter || bench) {
                if sense.sample(canFollow ? eye : nil,at:now,door:door) { cross(physical:true) }
            }
        }
        if destination == .garden && (phase == .opening || phase == .beyond || phase == .inside) {
            let t = max(0,Float(now-firstWater))
            stage.water(eye:eye,time:t,now:now)
            if reflowing && t>3.82 { reflowing = false }
        }
        updatePanel(eye:eye)
        #if DEBUG && targetEnvironment(simulator)
        if bench { advanceQA(now) }
        #endif
    }
    private func updatePanel(eye: XYZ) {
        guard let badge else { return }
        badge.isEnabled = phase != .opening && !(passage.speed>0 && compact)
        let prior = badgeYaw?.act(XYZ(0,0,-1)) ?? .zero
        let current = view.yaw.act(XYZ(0,0,-1))
        let step = simd_distance(badgeFoot ?? view.foot,view.foot)
        if badgeYaw == nil || simd_dot(prior,current) < 0.44 || step > 0.45 {
            let inSeat=isPit && seated && phase == .inside
            if isOrbit && phase == .inside {
                let anchor=view.world(XYZ(compact ? -0.398:0,view.eyeHeight-(compact ? 0.201:0.082),compact ? -0.646:-0.52))
                badge.look(at:eye,from:anchor,relativeTo:nil,forward:.positiveZ)
                badge.scale=XYZ(repeating:compact ? 0.64:0.526)
                badgeYaw=view.yaw;badgeFoot=view.foot
                return
            }
            let radius:Float=inSeat ? (compact ? 0.69:0.78) : 1.26
            let drop:Float=inSeat ? (compact ? 0.092:0.03) : (compact ? 0.473:0.40)
            let lateral:Float=compact ? (inSeat ? -0.322:-0.468):0
            let place = view.world(XYZ(lateral,view.eyeHeight-drop,-radius))
            badge.look(at:eye,from:place,relativeTo:nil,forward:.positiveZ)
            badge.scale = XYZ(repeating: (inSeat ? 0.56:1) * (compact ? 0.92 : 1.08))
            badgeYaw = view.yaw
            badgeFoot = view.foot
        }
    }
    #if DEBUG && targetEnvironment(simulator)
    /// Simulator only. Feed distances and joint positions through the production
    /// recognizer at display ticks. No recorded hand data or synthetic system events.
    private func feed(_ mode:String, _ t:Double, _ elapsed:Float) {
        let test=elapsed>0.25
        let left=mode=="spread" || mode=="half" || mode=="resume" || mode=="early"
        let lift=mode=="raise"
        let inspect=mode=="take" || mode=="turn" || mode=="back"
        let duration:Float = lift ? 1.93 : (inspect ? (mode=="back" ? 0.98 : 2.30) :
                                              (mode=="spread" ? 5.52 : 2.68))
        let u=smooth(0.39,duration,elapsed)
        let released=elapsed>duration+0.34
        let amplitude:Float=mode=="half" ? 0.158 : (mode=="resume" ? 0.221:0.363)
        let separation:Float=0.205+(left ? amplitude*u:0)
        let extra:XYZ
        switch mode {
        case "raise":extra=XYZ(0.012*u,0.161*u,-0.045*u)
        case "take":extra=XYZ(-0.02*u,0.02*u,0.03*u)
        case "turn":extra=XYZ(-0.26*u,0.09*sin(u*Float.pi),0)
        case "back":extra=XYZ(0.011*u,0,-0.157*u)
        default:extra = .zero
        }
        for r in [false,true] {
            let gap:Float = test && !released && (left || r) ? 0.012:0.046
            let p=XYZ((r ? 0.5:-0.5)*separation,view.eyeHeight-0.41,-0.52)+(r ? extra:.zero)
            attend.garden.update(rightHand:r,gap:gap,at:t,point:view.world(p))
        }
        if elapsed > duration+0.59 {
            probe=nil
            trace("probe \(mode) complete \(story.fraction) \(study.withdrawn)")
        }
    }
    private func driveProbe(_ t:Double) {
        guard let probe else { return }
        feed(probe,t,Float(t-probedAt))
    }
    private func advanceQA(_ now: Double) {
        let args = CommandLine.arguments
        if args.contains("--qa-tour") || args.contains("--qa-pit") {
            guard Int((now-started)*16) > qaStep else { return }
            qaStep = Int((now-started)*16)
            guard let text=lab.next() else {return}
            let action=text.trimmingCharacters(in:.whitespacesAndNewlines)
            if isOrbit && orbitalQA(action,now) {return}
            if isPit {
                trace("command "+action)
                if action=="trigger" || action=="triggerLeft" {
                    let r=action=="trigger"
                    let p=view.world(XYZ(r ? 0.22:-0.22,view.eyeHeight-0.20,-0.461))
                    Task {await attend.simulateTrigger(right:r,at:p)}
                    return
                }
                if action.hasPrefix("sun-"),let level=Float(action.dropFirst(4)),(0...120000).contains(level) {
                    stage?.pit?.measure(level)
                    trace("lamp "+String(level))
                    return
                }
                // Lab camera for visual QA. This code is excluded on the headset.
                if action.hasPrefix("lens-"),phase == .inside {
                    let name=String(action.dropFirst(5))
                    if name=="night",currentView != .apron, pitOpen {lookAt(.apron)}
                    if name=="inspect",currentView != .engine {lookAt(.engine)}
                    if name=="spread19",currentView != .display {lookAt(.display)}
                    if name=="heart19",currentView != .engine {lookAt(.engine)}
                    if name=="carbon19",currentView != .tail {lookAt(.tail)}
                    if name=="seat19",currentView != .cockpit {lookAt(.cockpit)}
                    cameraPath=PitCamera(start:now,path:name)
                    if let stage,fittingBase==nil {cameraPath?.at(now,base:view,room:stage.courtyard)}
                    trace("lens "+name)
                    return
                }
                if action.hasPrefix("pitch"), let p=Float(action.dropFirst(5)), abs(p)<80,
                   let stage {
                    cameraPath=nil
                    let base=currentView
                    labPitch=p*Float.pi/180
                    let tilt=simd_quatf(angle:p*Float.pi/180,axis:XYZ(1,0,0))
                    let rot=view.yaw*tilt*base.bearing
                    let rig=stage.courtyard
                    rig.orientation=rot
                    rig.position=view.foot+up*view.eyeHeight-rot.act(base.eye)
                    trace("tilt "+String(p))
                    return
                }
                switch action {
                case "soloLeft","soloRight","chestPull","finger","fist","liftbay","early","half","palm","glove","sweep","rev","rotate","relax","interrupted","wide","cover":
                    pitTest.start(action,now:now);return
                case "pull","dial","undial","push","tiltpart":benchTouch.start(action);return
                case "detail":examineUnit(.piston);return
                case "dnext":stepUnit(1);return
                case "dprev":stepUnit(-1);return
                case "dsplit":separateUnit();return
                case "dback":finishDetail();return
                case "dlog":
                    trace("detail state "+String(attend.serviceHands.opening)+" tilt "+String(attend.serviceHands.tilt)+" angle "+String(attend.serviceHands.angle))
                    return
                case "anatomy":cutawayMode();return
                case "service":serviceBay();return
                case "seat":lookAt(.cockpit);return
                case "chase":lookAt(.chase);return
                case "chase5","chase7":
                    lookAt(.chase)
                    labPitch=(action=="chase5" ? 5.0:7.0)*Float.pi/180
                    return
                case "exhibit":lookAt(.display);return
                case "apron":lookAt(.apron);return
                case "axle":lookAt(.axle);return
                case "hub":lookAt(.hub);return
                case "engine":lookAt(.engine);return
                case "tail":lookAt(.tail);return
                case "profile":lookAt(.profile);return
                case "arrival":lookAt(.arrival);return
                case "help":operate();return
                case "new":restartPit();return
                case "report":frameTrace.save();trace("saved performance");return
                case "hide":badge?.components.set(OpacityComponent(opacity:0));return
                case "show":badge?.components.set(OpacityComponent(opacity:1));return
                default: break
                }
            }
            switch action {
            case "raise","spread","half","resume","early","take","turn","back":
                attend.garden.reset()
                probe=action
                probedAt=now
                trace("probe "+action+" start")
            case "help":alternate()
            case "new":newGarden()
            case "pier":move(to:.pier)
            case "quarry":move(to:.quarry)
            case "gate": qaFrozen=nil; project()
            case "spark": project(); qaFrozen=0.193; trace("pulse")
            case "swirl": qaFrozen=1.13; trace("swirl")
            case "alive": qaFrozen=nil; lit=now-1.1; trace("alive")
            case "hold": qaHold=true; qaUntil=now+3.65
            case "release": qaHold=false; trace("released")
            case "inspect": keepFinder.toggle()
            case "left": attend.simLeft()
            case "enter": enterHere()
            case "tower": move(to:.tower)
            case "deer": move(to:.deer)
            case "court": move(to:.court)
            case "axis": move(to:.axis)
            case "replay": replay()
            case "compact": controls()
            case "clear": clearDoor()
            case "volume": toggleSound()
            case "test":
                if let door, phase == .beyond {
                    var f = Threshold()
                    for i in 0...140 {
                        let p = door.base.world(XYZ(0,door.base.eyeHeight,-0.015*Float(i)))
                        if f.sample(p,at:Double(i)*0.0125,door:door) {
                            trace("simulated walk")
                            cross(physical:true)
                            break
                        }
                    }
                }
            default: break
            }
            return
        }
        if qaStep == 0 && now-started > 1 && !args.contains("--qa-wrist") {
            qaStep = 1; project()
        } else if qaStep == 1 && phase == .beyond && now-lit > 4.5 && !args.contains("--qa-gate") {
            qaStep = 2; enterHere()
        } else if qaStep == 2 && now-lit > 7 {
            qaStep = 3
            if args.contains("--qa-tower") { move(to:.tower) }
            if args.contains("--qa-deer") { move(to:.deer) }
            if args.contains("--qa-loop") { replay() }
            if args.contains("--qa-clear") { clearDoor() }
        }
    }
    #endif
    func trace(_ s: String) {
        #if DEBUG && targetEnvironment(simulator)
        lab.append(s)
        #endif
    }
}
