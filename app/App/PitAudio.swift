import Foundation
import RealityKit
import simd

/// Only audio playback. The ignition, shutter and assembly clock are all
/// driven by the same PitRun state. Every emitter is local to its part.
@MainActor final class PitAudio {
    private var assets=[String:AudioFileResource]()
    private var points=[String:Entity]()
    private var playback=[String:AudioPlaybackController]()
    private var primed=[String:AudioPlaybackController]()
    private var oldRPM:Float = -1
    private var lastPitch:Double = -5
    private var servo=false, fired=false, shutter=false
    private let clips=["Driver","SeatNut","Impact","Ratchet","Sweep","Catch","Start","Roll","Tone","Release","ShiftUp","ShiftDown","Latch","Cylinder","Liner","Hinge"]
    private let loops=["Air","Servo","Low","High","Roadbed","Slipstream","Compressor"]
    func load(_ rig:Entity) async throws {
        for name in clips+loops {
            let item=Entity()
            var sound=SpatialAudioComponent(reverbLevel:-21)
            let loop=loops.contains(name)
            sound.distanceAttenuation = .rolloff(factor:loop ? 0.14:0.20)
            item.components.set(sound)
            item.name="FX "+name
            rig.addChild(item)
            points[name]=item
            let spec=AudioFileResource.Configuration(shouldLoop:loop,shouldRandomizeStartTime:false)
            let url=Art.file("Pit/"+name+".wav")
            let audio=try await AudioFileResource(contentsOf:url,configuration:spec)
            assets[name]=audio
            // Prepare each first trigger before the first hand gesture.
            primed[name]=item.prepareAudio(audio)
        }
    }
    func cut() {
        for p in playback.values { p.stop() }
        playback.removeAll(keepingCapacity:true)
        oldRPM = -1
        lastPitch = -5
        lastDetail = -1;detailPart=nil;lastCatch = -1
        servo=false;fired=false;shutter=false
    }
    private func play(_ name:String,_ point:XYZ,_ gain:Double, rate:Double=1) {
        guard let e=points[name], let s=assets[name] else {return}
        e.position=point
        playback[name]?.stop()
        let voice=primed.removeValue(forKey:name) ?? e.prepareAudio(s)
        voice.gain=gain
        voice.speed=rate
        voice.play()
        playback[name]=voice
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("--qa-pit") {
            let row="\(Date().timeIntervalSince1970)\t\(name)\t\(point.x)\t\(point.y)\t\(point.z)\t\(gain)\t\(rate)\n"
            PitPerformance.cues.append(row)
        }
        #endif
    }
    private var lastDetail:Float = -1
    private var lastCatch:Double = -1
    private var detailPart:DetailGroup?
    func detail(_ module:DetailGroup?,aperture:Float,clock:Double) {
        guard let module else {lastDetail = -1;detailPart=nil;return}
        let c=DetailRig.centre
        if module != detailPart {
            detailPart=module
            lastDetail=aperture
            lastCatch=clock
            play("Catch",c,-18.2,rate:1.17)
            return
        }
        let ticks:[Float]=module == .clutch ? [0.09,0.24,0.40,0.55,0.71,0.89]:[0.12,0.46,0.91]
        let opening=aperture>lastDetail
        let falling=aperture<lastDetail
        let live=clock-lastCatch>0.096 && lastDetail>=0
        if live && falling && lastDetail>0.06 && aperture<=0.06 {
            play("SeatNut",c,-14.8,rate:1.29)
            lastCatch=clock
        } else if live && (opening || falling) {
            for p in ticks where (opening && lastDetail<p && aperture>=p) || (falling && lastDetail>p && aperture<=p) {
                let at=c+DetailRig.facing.act(XYZ((p-0.5)*0.52,0,0))
                play("Ratchet",at,-17.8,rate:0.934+Double(p)*0.422)
                lastCatch=clock
                break
            }
        }
        lastDetail=aperture
    }
    func fire(_ old:PitRun?,_ run:PitRun,clock:Double,yaw:Float) {
        if playback["Air"] == nil {play("Air",XYZ(0,2.7,1),-17)}
        let active=run.active && !run.isInsideCar
        let center=run.step == .wheel ? XYZ(-0.94,0.45,-1.76) : XYZ(0,0.74,0.95)
        if active != servo {
            servo=active
            if active {
                if playback["Servo"] == nil { play("Servo",center,-64) }
                points["Servo"]?.position=center
                playback["Servo"]?.fade(to:-12,duration:0.18)
                play("Driver",center,-7,rate:run.step == .wheel ? 1.14:0.83)
            } else {
                playback["Servo"]?.fade(to:-70,duration:0.16)
            }
        }
        let a=old ?? run
        if run.wheel != a.wheel {
            for (p,key,rate) in [(Float(0.263),"Impact",1.28),(0.425,"SeatNut",0.91),
                            (0.603,"Ratchet",1.18),(0.806,"Impact",0.87),(0.998,"SeatNut",1.18)] where p>a.wheel && p<=run.wheel {
                play(key,XYZ(-0.87,0.35,-1.70),-5,rate:rate)
            }
        }
        if run.car != a.car {
            let beats:[(Float,String,XYZ,Double)]=[
                (0.12,"Driver",XYZ(0,0.31,1.07),0.94),(0.27,"Impact",XYZ(0,0.388,1.28),0.82),
                (0.345,"SeatNut",XYZ(-0.51,0.35,0.25),0.86),(0.45,"Ratchet",XYZ(0.82,0.36,-1.74),1.1),
                (0.565,"Impact",XYZ(0,0.45,-1.616),1.08),(0.635,"SeatNut",XYZ(-0.46,0.46,0.19),1.18),
                (0.687,"Impact",XYZ(0.8,0.37,-1.7),0.91),(0.737,"Driver",XYZ(0,0.8,1.38),1.32),
                (0.809,"Ratchet",XYZ(-0.752,0.36,1.70),0.82),(0.858,"SeatNut",XYZ(0,0.68,0),1.26),
                (0.91,"Impact",XYZ(0,0.14,-2.42),1.11),(0.966,"SeatNut",XYZ(0,0.97,-0.22),0.78),
                (1,"Release",XYZ(0,0.862,2.19),0.92)]
            for (p,key,loc,rate) in beats where p>a.car && p<=run.car {play(key,loc,-7,rate:rate)}
        }
        if run.car<a.car {
            for (k,rate) in [(Float(0.937),0.78),(0.812,0.91),(0.73,1.07),(0.602,0.89),(0.511,1.25),(0.284,0.91)] where k<a.car && k>=run.car {
                play(k<0.3 ? "SeatNut":"Ratchet",XYZ(0,0.73,1.26),-11,rate:rate)
            }
        }
        if run.section>0.87 && a.angle != run.angle {
            for piston in PowerStroke.cylinders {
                let t=piston.fire
                let passed=(a.angle<t && run.angle>=t) || (a.angle>run.angle && (t>a.angle || t<=run.angle))
                guard passed else {continue}
                let offset=piston.bearing-PowerStroke.main+piston.normal*0.1636
                let mount=simd_quatf(angle:yaw,axis:up).act(offset)
                let spot=PowerStroke.origin+PowerStroke.magnify*mount
                let speed=0.944+0.028*Double(piston.j)+0.017*Double(piston.s)
                play("Cylinder",spot,-7.41,rate:speed)
            }
        }
        if run.step == .helmet && a.step != .helmet {
            let place=run.fitting.beside ? HelmetFitting.eye:PitView.cockpit.eye
            play("Liner",place+XYZ(0,0.155,-0.112),-8.4)
        }
        if a.visor<0.088 && run.visor>=0.088 {
            play("Hinge",PitView.cockpit.eye+XYZ(-0.13,0.071,-0.11),-9.1,
                 rate:run.inSeat>0.35 && run.visor<0.1 ? 0.942:1.03)
        }
        guard run.step == .ignition else {
            if fired {
                for k in ["Low","High","Start","Roll","Tone","Release","Roadbed","Slipstream","Compressor","ShiftUp","ShiftDown"] { playback.removeValue(forKey:k)?.stop() }
                playback["Air"]?.fade(to:-17,duration:0.28)
                fired=false;shutter=false;oldRPM = -1
            }
            return
        }
        let motor=XYZ(0,0.59,1.042)
        if !fired {
            fired=true
            playback["Air"]?.fade(to:-25,duration:0.18)
            if run.fireTime<0.65 {
                play("Latch",XYZ(0,0.65,-0.26),-4)
                play("Start",motor,-6)
            }
            play("Low",motor,-64,rate:0.61)
            play("High",XYZ(0,0.46,1.91),-64,rate:0.48)
            play("Compressor",XYZ(-0.25,0.61,1.13),-64,rate:0.82)
            play("Slipstream",XYZ(0.071,1.04,-0.26),-64,rate:0.67)
            play("Roadbed",XYZ(-0.185,0.057,-0.071),-64,rate:0.61)
        }
        if run.fireTime>0.65 && run.fireTime<3.64 && !shutter && !run.pitOpen {
            play("Roll",XYZ(0,1.7,-7.701),-7)
            shutter=true
        }
        if run.gear != a.gear && run.gear>0 {
            let upshift=run.gear>a.gear
            play(upshift ? "ShiftUp":"ShiftDown",XYZ(0.012,0.37,0.749),upshift ? -6:-8,
                 rate:0.879+Double(run.gear)*0.031)
        }
        let prior=PitClock(a),now=PitClock(run)
        if now.lightCount>prior.lightCount {play("Tone",XYZ(0,0.74,-0.32),-13,rate:1.0)}
        if now.roadGreen && !prior.roadGreen {play("Release",XYZ(0,0.74,-0.32),-11,rate:1.36)}
        if clock-lastPitch>0.026 || abs(oldRPM-run.rpm)>480 {
            lastPitch=clock;oldRPM=run.rpm
            let t=Double(smooth(5780,9450,run.rpm))
            let air=Double(smooth(2,84,run.speed))
            let contact=Double(smooth(0,52,run.speed))
            let force=Double(run.throttle)
            let cut=Double(sat(run.drive.shiftHold/0.094))*7.5
            playback["Air"]?.gain = -25-36*contact
            playback["Roadbed"]?.speed=0.568+0.925*contact
            playback["Roadbed"]?.gain = -60+41*sqrt(contact)+Double(run.drive.brake)*6
            playback["Slipstream"]?.speed=0.67+0.826*air
            playback["Slipstream"]?.gain = -64+48*pow(air,0.42)
            playback["Compressor"]?.speed=0.678+0.412*t+0.29*force
            playback["Compressor"]?.gain = -54+12*t+13*force
            let awake=Double(smooth(0.15,0.52,run.fireTime))
            playback["Low"]?.speed=Double(max(0.48,min(1.89,run.rpm/4920)))
            playback["High"]?.speed=Double(max(0.44,min(1.58,run.rpm/10240)))
            playback["Low"]?.gain = -64+awake*(53.0-20.0*t+3*force)-cut
            playback["High"]?.gain = -64+awake*(24.0+26.0*t+6*force)-cut
        }
    }
}
