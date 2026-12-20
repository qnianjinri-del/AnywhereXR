#if DEBUG && targetEnvironment(simulator)
import Foundation
import simd
/// All access is on LabChannel.disk. Keep a file handle rather than
/// replacing thousands of small files during a single uninterrupted run.
/// The reader accepts only complete, newline-terminated records.
private final class LabStream: @unchecked Sendable {
    private var handle:FileHandle?
    func append(_ line:String,at url:URL) {
        do {
            if handle == nil {
                _=FileManager.default.createFile(atPath:url.path,contents:nil)
                handle=try FileHandle(forWritingTo:url)
            }
            try handle?.write(contentsOf:Data(line.utf8))
        } catch {
            try? handle?.close()
            handle=nil
        }
    }
    deinit { try? handle?.close() }
}
/// The test device is backed by a removable disk. Its writes, command
/// polling and snapshot files must never synchronously delay hand processing.
/// Serializing writes also guarantees that a reader cannot see an old event
/// after reading a newer one. No copy of this target exists on the headset.
@MainActor final class LabChannel {
    private let root = URL.cachesDirectory
    private let disk = DispatchQueue(label:"atelier.probe.files",qos:.utility)
    private var pending=false
    private var received:String?
    private var telemetryBusy=false
    private let pulse=LabStream(), log=LabStream()
    func next()->String? {
        let value=received;received=nil
        if !pending {
            pending=true
            let target=root.appendingPathComponent("GardenTest.step")
            disk.async { [weak self] in
                let command=try? String(contentsOf:target,encoding:.utf8)
                if command != nil {try? FileManager.default.removeItem(at:target)}
                Task { @MainActor [weak self] in
                    self?.received=command
                    self?.pending=false
                }
            }
        }
        return value
    }
    func sample(_ s:String) {
        if telemetryBusy {return}
        telemetryBusy=true
        let p=root.appendingPathComponent("LiveRace.tsv")
        disk.async { [weak self,pulse] in
            pulse.append(s,at:p)
            Task { @MainActor [weak self] in self?.telemetryBusy=false }
        }
    }
    func append(_ s:String) {
        let p=root.appendingPathComponent("Anywhere-QA.txt")
        let line="\(Date()) \(s)\n"
        disk.async { [log] in log.append(line,at:p) }
    }
}
/// Synthetic hand chains enter at the same classifier used by ARKit. No
/// synthetic events are injected into the operating system. Omitted in Release.
struct StudyProbe {
    private var action:String?
    private var t:Float=0
    mutating func start(_ cmd:String) {action=cmd;t=0}
    mutating func apply(_ now:Double,dt:Float,into touch:inout ServiceHands,axis:XYZ)->String? {
        guard let s=action else {return nil}
        let first=t==0
        t+=min(dt,0.053)
        let pair=s=="pull" || s=="push"
        let u=smooth(0.607,pair ? 1.59:2.38,t)
        let end:Float=pair ? 1.68:2.55
        let gap:Float = t<0.51 || t>end ? 0.059:0.012
        for r in [true,false] where r || pair {
            let f=s=="push" ? 1-u:u
            let dy:Float=s=="tiltpart" ? -0.117*sin(u*Float.pi):0
            let dx:Float = pair ? (0.121+f*0.167)*(r ? 1:-1) : (u-0.50)*0.39*(s=="dial" ? 1:-1)
            touch.sample(right:r,gap:gap,point:axis*dx+XYZ(0,1.15+dy,-0.40),at:now)
        }
        if t>end+0.167 {
            action=nil
            return "pinch \(s) end \(touch.angle)"
        }
        return first ? "pinch \(s) start":nil
    }
}
struct PitProbe {
    private var kind:String?
    private var t:Float=0
    private var from:PitRun.Step?
    private var first=true
    mutating func start(_ s:String,now:Double) {
        t=0;kind=s;first=true;from=nil
    }
    mutating func apply(_ now:Double,dt:Float,hands:inout PitHands,run:PitRun) -> String? {
        guard let kind else {return nil}
        if from==nil {from=run.step}
        t+=min(dt,0.056)
        var position=XYZ(0.125,-0.18,-0.43)
        let read=run.step == .helmet
        var two=false,theta:Float=0,duration:Float=1.4
        var curl=smooth(0.50,0.75,t)
        let done=from != run.step
        var per:[Float]?
        switch kind {
        case "early":curl=1
        case "finger":per=[0.04,curl,curl,curl]
        case "half":duration=1.61
        case "liftbay":duration=(t>1 && run.car<=PitRun.servicePose && !run.openingBay) ? t:10
        case "fist":
            // A held fist is a sustained stream of new measurements. The
            // release test below is separate from this acquisition fixture.
            duration=done ? t:10
        case "palm","relax":duration=0.50;curl=0
        case "glove":duration=0.93;curl=0;position.y=0.169-smooth(0.3,0.865,t)*0.097
        case "chestPull":
            duration=1.36;curl=0.19
            position.y = -0.207 - smooth(0.38,1.12,t)*0.14
        case "soloLeft","soloRight":
            duration=4.62
            let sign:Float=kind=="soloLeft" ? -1:1
            theta=sign*(0.78*smooth(1.16,1.83,t)-1.48*smooth(2.36,3.23,t))
            position=XYZ(0.145*sign*cos(theta),-0.171-0.145*sign*sin(theta),-0.453)
            if t>3.94 {curl=0.05}
        case "sweep","cover":
            duration=1.68;curl=0
            position.y=0.138-smooth(0.53,1.28,t)*0.35
        case "wide":
            position.x=0.55;duration=1.6;curl=0
            position.y=0.138-smooth(0.49,1.14,t)*0.35
        case "rev":duration=2.90
        case "rotate":
            two=true;duration=4.90
            theta=0.79*smooth(0.96,1.92,t)-1.57*smooth(2.38,3.57,t)+0.78*smooth(3.932,4.72,t)
        case "interrupted":duration=1.32
        default:break
        }
        if t>=duration {
            if kind != "interrupted" {
                for side in [false,true] { hands.update(right:side,sample:nil,time:now,relative:nil,readingVisor:false) }
            }
            self.kind=nil
            return "joint \(kind) end \(run.wheel) \(run.car) \(run.visor) \(run.step)"
        }
        for right in [true,false] where (right == (kind != "soloLeft")) || two {
            let p = two ? XYZ(0.161*cos(theta),0.161*sin(theta),0)*(right ? 1:-1)+XYZ(0,-0.17,-0.376):position
            let input=PalmFixture.shape(curl,palm:p,angle:0.47,fingers:per)
            hands.update(right:right,sample:input,time:now,relative:p,readingVisor:read,allowStart:kind != "early" && (run.step == .wheel || (run.step == .ignition && !run.green)))
        }
        if first {first=false;return "joint "+kind+" start"}
        return nil
    }
}
@MainActor struct PitPerformance {
    static var cues=""
    private var lastSample:Double?
    private var delta=[Float]()
    private var start:Double?
    private var events=""
    mutating func reset() {
        self=PitPerformance()
        Self.cues=""
        for name in ["PitCues.tsv","PitData.tsv","PitTiming.txt"] {
            try? "".write(to:URL.cachesDirectory.appendingPathComponent(name),atomically:true,encoding:.utf8)
        }
    }
    mutating func event(_ line:String){events+=line}
    mutating func sample(dt:Float,now:Double,run:PitRun,marker:PitView) {
        if start==nil {start=now}
        if let t=lastSample, t<now && delta.count<100000 {delta.append(Float(now-t))}
        lastSample=now
    }
    func save() {
        try? Self.cues.write(to:URL.cachesDirectory.appendingPathComponent("PitCues.tsv"),atomically:true,encoding:.utf8)
        let a=delta.sorted()
        if a.isEmpty{return}
        let note="ticks \(a.count) total \(a.reduce(0,+)) p50 \(a[a.count/2]) p95 \(a[a.count*95/100]) max \(a.last ?? 0)\n"
        try? note.write(to:URL.cachesDirectory.appendingPathComponent("PitTiming.txt"),atomically:true,encoding:.utf8)
        try? events.write(to:URL.cachesDirectory.appendingPathComponent("PitData.tsv"),atomically:true,encoding:.utf8)
    }
}
#endif
