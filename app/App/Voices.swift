import Foundation
import RealityKit

@MainActor final class Voices {
    private var points: [String:Entity] = [:]
    private var audio: [String:AudioFileResource] = [:]
    private var running: [String:AudioPlaybackController] = [:]
    private let emit: [(String, XYZ, Double)] = [
        ("Rush", XYZ(-14.7,3.8,4.28),-7), ("Rill", XYZ(14.7,4.6,4.35),-7),
        ("Basin", XYZ(0,1.06,3.08),-4), ("Grove", XYZ(4.2,4,24.1),-12)
    ]
    var on = true
    private var water = false
    private var turning = false
    private let events = ["Lift","Seat","Drum0","Drum1","Drum2","Dawn","Stir"]
    func prepare(root: Entity,portalOnly:Bool=false) async throws {
        let keys=portalOnly ? ["Open","Enter"] : ["Rush","Rill","Basin","Grove","Open","Enter"]+events
        for key in keys {
            let e = Entity()
            let loop = ["Rush","Rill","Basin","Grove","Stir"].contains(key)
            var sound = SpatialAudioComponent(reverbLevel:-18)
            sound.distanceAttenuation = .rolloff(factor:events.contains(key) ? 0.125 : (loop ? 0.28:0.64))
            e.components.set(sound)
            e.name = key
            root.addChild(e)
            points[key] = e
            let config = AudioFileResource.Configuration(shouldLoop:loop,shouldRandomizeStartTime:loop)
            audio[key] = try await AudioFileResource(contentsOf:Art.file(key+".wav"),configuration:config)
        }
    }
    #if DEBUG && targetEnvironment(simulator)
    // Simulator recordings omit audio. Export cue times and sound positions
    // for a separate stereo audition. Never records the room or system output.
    private var transitLog=String()
    func saveTransit() {
        try? transitLog.write(to:URL.cachesDirectory.appendingPathComponent("GardenCues.txt"),atomically:true,encoding:.utf8)
    }
    private func marker(_ name: String,_ p: XYZ) {
        guard CommandLine.arguments.contains("--qa-tour") || CommandLine.arguments.contains("--qa-orbit") else { return }
        let path=URL.cachesDirectory.appendingPathComponent("GardenCues.txt")
        let row="\(Date().timeIntervalSince1970) \(name) \(p.x) \(p.y) \(p.z)\n"
        if CommandLine.arguments.contains("--qa-orbit") {transitLog+=row;return}
        let prior=(try? String(contentsOf:path,encoding:.utf8)) ?? ""
        try? (prior+row).write(to:path,atomically:true,encoding:.utf8)
    }
    #endif
    func cue(_ key: String, _ p: XYZ) {
        guard on, let e = points[key], let clip = audio[key] else { return }
        #if DEBUG && targetEnvironment(simulator)
        marker(key,p)
        #endif
        e.position = p
        running[key]?.stop()
        let instance = e.prepareAudio(clip)
        instance.gain = events.contains(key) ? -3 : -8
        instance.play()
        running[key] = instance
    }
    func pan(garden: Entity, door: XYZ?) {
        for (source,p,_) in emit {
            points[source]?.position = door ?? garden.position + garden.orientation.act(p)
        }
    }
    func fountain(_ garden: Entity) {
        water=true
        flow(garden:garden)
    }
    func shift(_ moving: Bool, at point: XYZ) {
        points["Stir"]?.position=point
        guard moving != turning, on, let src=points["Stir"], let sound=audio["Stir"] else { return }
        turning=moving
        #if DEBUG && targetEnvironment(simulator)
        marker(moving ? "StirIn" : "StirOut",point)
        #endif
        if running["Stir"] == nil && moving {
            let rumble=src.prepareAudio(sound)
            rumble.gain = -72
            rumble.play()
            running["Stir"]=rumble
        }
        running["Stir"]?.fade(to:moving ? -8 : -76,duration:moving ? 0.24 : 0.18)
    }
    func progress(from prior:Restoration,to book:Restoration,garden:Entity) {
        let here=garden.position, yaw=garden.orientation
        for (i,t) in [Float(0.21),0.356,0.49,0.63,0.745,0.852,0.946].enumerated() {
            if prior.fraction<t && book.fraction>=t {
                let p=XYZ(i%2==0 ? -7.22:7.4,Float(i)*1.16+0.66,-Float(i)*1.72)
                cue("Drum"+String(i%3),here+yaw.act(p))
            }
        }
        if prior.fraction<1 && book.fraction==1 { cue("Dawn",here + yaw.act(XYZ(0,5,-2))) }
        if !prior.finished && book.finished { fountain(garden) }
    }
    func flow(garden: Entity, door: XYZ? = nil) {
        pan(garden:garden,door:door)
        if !on { return }
        if running["Stir"] == nil, let point=points["Stir"],let audio=audio["Stir"] {
            let engine=point.prepareAudio(audio)
            engine.gain = -86
            engine.play()
            running["Stir"]=engine
        }
        for (source,_,level) in emit {
            guard source=="Grove" || water else { continue }
            guard let e = points[source], let a = audio[source] else { continue }
            if running[source] == nil {
                #if DEBUG && targetEnvironment(simulator)
                marker(source,e.position)
                #endif
                let voice = e.prepareAudio(a)
                voice.gain = -70
                voice.play()
                running[source] = voice
            }
            running[source]?.fade(to:level - (door == nil ? 0 : 16),duration:door == nil ? 0.65 : 1.55)
        }
    }
    func dry() { stop(); water=false }
    func stop() {
        turning=false
        for voice in running.values { voice.stop() }
        running.removeAll()
    }
}
