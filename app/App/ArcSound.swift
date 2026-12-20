import Foundation
import RealityKit
import simd

@MainActor final class ArcSound {
    @MainActor private final class Track {
        let source:Entity
        let file:AudioFileResource
        var player:AudioPlaybackController?
        var initial:AudioPlaybackController?
        var decibels = -80.0
        var speed=1.0
        init(_ entity:Entity,_ sound:AudioFileResource) {
            source=entity;file=sound;initial=entity.prepareAudio(sound)
        }
    }
    private let loops=["CabinAir","Radiance","Actuator","Transit","Vernier"]
    private let singles=["OpenPins","DockPins","Trip","LiftDeck","Notch","Beacon","Center","Sunset","Wings","Signal","Zenith","Corona"]
    private var tracks:[String:Track]=[:]
    private var running=false
    private var previous=ArcFlight()
    private var notchAt:Float = -1
    private var pickAt:Float = -3
    private var nextDawn:Float=0
    private var nextSunset:Float=0
    private var tickAt:Float = -1
    private var hinge:Float=0
    private var propulsion:Float=0
    private var lastStep:Float=0
    private var eye=XYZ.zero
    var audible=true {didSet{if !audible {quiet()}}}
    var enabled=false {didSet{if !enabled {quiet()}}}
    #if DEBUG && targetEnvironment(simulator)
    private var log=String()
    private func event(_ key:String,_ point:XYZ,_ dB:Double,_ rate:Double,_ ramp:Double) {
        guard CommandLine.arguments.contains("--qa-orbit") else{return}
        let p=point-eye
        log+="\(Date().timeIntervalSince1970)\t\(key)\t\(p.x)\t\(p.y)\t\(p.z)\t\(dB)\t\(rate)\t\(ramp)\n"
    }
    func save() {
        try? log.write(to:URL.cachesDirectory.appendingPathComponent("ArcCue.tsv"),atomically:true,encoding:.utf8)
    }
    #endif
    func load(_ room:Entity) async throws {
        for name in loops+singles {
            try Task.checkCancellation()
            let e=Entity()
            var spatial=SpatialAudioComponent(reverbLevel:-24)
            let music=["Radiance","Zenith","Corona","Sunset"].contains(name)
            spatial.distanceAttenuation = .rolloff(factor:music ? 0.023:0.115)
            e.name="Arc · "+name
            room.addChild(e)
            e.components.set(spatial)
            let conf=AudioFileResource.Configuration(shouldLoop:loops.contains(name),shouldRandomizeStartTime:false)
            let asset=try await AudioFileResource(contentsOf:Art.file("Orbit/"+name+".wav"),configuration:conf)
            tracks[name]=Track(e,asset)
        }
    }
    func quiet(){
        guard running else{return}
        for v in tracks.values {v.player?.stop();v.player=nil;v.decibels = -80;v.speed=1}
        running=false
        #if DEBUG && targetEnvironment(simulator)
        event("-",eye,-80,1,0)
        #endif
    }
    func reset() {
        enabled=false
        previous=ArcFlight()
        notchAt = -1;pickAt = -3;nextDawn=0;nextSunset=0;tickAt = -1
        hinge=0;propulsion=0;lastStep=0
    }
    private func cue(_ name:String,_ point:XYZ,_ level:Double,_ speed:Double=1) {
        guard let v=tracks[name] else{return}
        v.source.position=point
        v.player?.stop()
        let player=v.initial ?? v.source.prepareAudio(v.file)
        v.initial=nil
        player.gain=level;player.speed=speed
        player.play();v.player=player
        v.decibels=level;v.speed=speed
        #if DEBUG && targetEnvironment(simulator)
        event(name,point,level,speed,0)
        #endif
    }
    private func bed(_ k:String,_ position:XYZ,_ gain:Double,_ rate:Double=1,_ ramp:Double=0.145) {
        guard let v=tracks[k] else{return}
        if v.player==nil {cue(k,position,-76,rate)}
        guard let player=v.player else{return}
        let shifted=simd_distance(v.source.position,position)>0.066
        if shifted {v.source.position=position}
        let pitch=abs(v.speed-rate)>0.023
        let adjust=abs(v.decibels-gain)>0.71
        if pitch {v.speed=rate;player.speed=rate}
        if adjust {v.decibels=gain;player.fade(to:gain,duration:ramp)}
        #if DEBUG && targetEnvironment(simulator)
        if adjust || pitch || shifted {event(k,position,gain,rate,ramp)}
        #endif
    }
    func tick(_ f:ArcFlight) {
        let p=previous
        previous=f
        guard enabled,audible else{return}
        let dt=min(0.09,max(0.0001,f.seconds-p.seconds))
        let t=f.seconds
        eye=f.eye
        let desk=XYZ(0,-0.297,0.731)
        let plug=ArcFlight.datum
        let yoke=XYZ(0,0.16,-1.435)
        if !running {
            tickAt = -1
            running=true
            if t<1.1 {cue("Beacon",eye+XYZ(-0.62,0.22,-0.58),-19,0.925)}
        }
        if f.moon.amount>0.28 && p.moon.amount<=0.28 {
            cue("Beacon",eye+f.moon.center,-15.5,1.275)
        }
        if f.moon.rotating && !p.moon.rotating {
            cue("Center",eye+f.moon.center,-21.45,1.382)
        }
        let load=sat(abs(f.window-p.window)/dt*1.998)
        let velocity=sat(simd_distance(f.eye,p.eye)/(dt*1.94))
        hinge+=(load-hinge)*(1-exp(-dt*(load>hinge ? 24:8)))
        propulsion+=(velocity-propulsion)*(1-exp(-dt*(velocity>propulsion ? 6.5:3.11)))
        let exterior=Double(smooth(0.51,4.49,-eye.z))
        let window=Double(smooth(0,1,f.window))
        if t>tickAt+0.034 {
            tickAt=t
            bed("CabinAir",XYZ(-1.82,0.611,1.931),-22-5.5*window-42*exterior,1,0.37)
            bed("Radiance",eye+XYZ(0.18,1.65,2.62),-45+window*13+9*exterior,1,0.47)
            bed("Actuator",yoke,-66+49*sqrt(Double(hinge)),0.68+Double(hinge)*0.53,0.066)
            bed("Transit",eye+XYZ(0,-0.62,1.32),-65+46*sqrt(Double(propulsion)),0.68+Double(propulsion)*0.47)
            let ship=f.shipPose(reduced:false).0
            let near=Double(smooth(0.01,0.95,f.cruise)*(1-smooth(0.57,0.87,f.dock)))
            bed("Vernier",ship,-63+near*42,0.81+0.49*Double(f.dock)+(f.aiming ? 0.166:0),0.245)
        }
        for name in ["Corona","Zenith","Sunset"] {
            if let v=tracks[name],v.player != nil {
                v.source.position=eye+XYZ(-0.332,0.417,-1.79)
            }
        }
        if f.window>0.026 && p.window<=0.026 {cue("OpenPins",yoke,-8.57)}
        if Int(p.window*17) != Int(f.window*17) && t-notchAt>0.077 {
            cue("Notch",desk,-16.5,0.951+0.149*Double(f.window));notchAt=t
        }
        if (f.window>=0.99 && p.window<0.99) || (f.window<0.014 && p.window>=0.014){
            cue("Trip",yoke,-13,f.window>0.1 ? 1:0.81)
        }
        if f.lever>0 && p.lever<=0 {cue("LiftDeck",desk,-12.5)}
        if f.sun >= -0.175 && p.sun < -0.175 && t>=nextDawn {
            cue("Zenith",eye+XYZ(-0.3,0.4,-1.79),-10.2);nextDawn=t+11
        }
        if f.sun < -0.306 && p.sun >= -0.306 && t>=nextSunset {
            cue("Sunset",eye+XYZ(-0.3,0.4,-1.79),-17.4);nextSunset=t+5.5
        }
        if f.moving && !p.moving {cue("Center",eye+XYZ(0.42,-0.153,-0.83),-19,0.827)}
        if f.aiming && !p.aiming && t-pickAt>1.4 {cue("Notch",plug,-12,1.39);pickAt=t}
        if f.dockGoal>0 && p.dockGoal==0 {cue("Center",plug,-11,1.028)}
        if f.dock>0.32 && p.dock<=0.32 {cue("LiftDeck",plug-up*0.82,-13.8,0.801)}
        if f.dock>0.91 && p.dock<=0.91 {cue("DockPins",plug-up*0.32,-7.82)}
        if f.unfold>0 && p.unfold<=0 {cue("Wings",plug,-12.17)}
        if f.retracting && !p.retracting {cue("Wings",plug,-15.06,1.139)}
        if f.retracting && p.dock==1 && f.dock<1 {cue("OpenPins",plug,-9.76,0.88)}
        if f.signalAge>=0 && p.signalAge<0 {
            cue("Signal",eye+XYZ(-0.279,0.811,-1.67),-12.3)
            cue("Corona",eye+XYZ(-0.3,0.4,-1.79),-9.7)
        }
    }
}
