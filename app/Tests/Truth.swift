import Foundation
import simd

extension Surface {
    func export(_ file: URL) throws {
        precondition(valid())
        var low = XYZ(repeating:.infinity)
        var high = XYZ(repeating:-.infinity)
        for v in vertices { low = simd_min(low,v.p); high = simd_max(high,v.p) }
        let info: [UInt32] = [0x44335257,1,UInt32(count),UInt32(indices.count)]
        let bounds: [Float] = [low.x,low.y,low.z,high.x,high.y,high.z]
        var bytes = info.withUnsafeBytes { Data($0) }
        bounds.withUnsafeBytes { bytes.append(contentsOf:$0) }
        vertices.withUnsafeBytes { bytes.append(contentsOf:$0) }
        indices.withUnsafeBytes { bytes.append(contentsOf:$0) }
        try bytes.write(to:file,options:.atomic)
    }
}

@main enum Truth {
    static func input() {
        var pinch = PinchPair()
        func contact(_ d: Float?, _ t: Double) -> Bool { pinch.update(gap:d, at:t) }
        precondition(!contact(0.008, 0.01))
        precondition(!contact(0.040, 0.06))
        precondition(!contact(0.014, 0.125))
        precondition(!contact(0.011, 0.20))
        precondition(!contact(0.027, 0.26))
        precondition(!contact(0.011, 0.32))
        precondition(!contact(0.050, 0.36))
        precondition(contact(0.011, 0.43))
        precondition(!contact(0.056, 0.51))
        precondition(!contact(0.012, 0.65))
        precondition(!contact(0.049, 1.78))
        precondition(!contact(0.012, 1.89))
        precondition(!contact(nil, 2.19))
        precondition(!contact(0.015, 2.24))
        for i in 1...8 { precondition(!contact(0.054,2.24+0.1*Double(i))) }
        precondition(!contact(0.011, 3.12))
        var checks = 0
        for degrees in stride(from:0,to:360,by:20) {
            let yaw = Float(degrees) / 180 * .pi
            for height: Float in [0.86,1.3,1.55,1.95,2.12] {
                let base = ViewBase(eye:XYZ(-4,height,1.17),look:XYZ(sin(yaw),0.15,-cos(yaw)))
                let door = WaterDoor(base:base)
                for sideways: Float in [0.0,1.51] {
                    var gate = Threshold()
                    var hits: [Int] = []
                    for i in 0...200 {
                        let p = base.world(XYZ(sideways,height,-Float(i)*0.012))
                        if gate.sample(p,at:Double(i)/80,door:door) { hits.append(i) }
                    }
                    if sideways == 0 {
                        precondition(hits.count == 1 && (150...153).contains(hits[0]))
                    } else { precondition(hits.isEmpty) }
                    checks += 1
                }
                var seal = Threshold()
                for i in 0..<90 {
                    precondition(!seal.sample(base.world(XYZ(0,height,-1)),at:Double(i)/80,door:door))
                }
                precondition(!seal.sample(base.world(XYZ(0,height,-1.96)),at:1.13,door:door))
                precondition(!seal.sample(nil,at:1.14,door:door))
                precondition(!seal.sample(base.world(XYZ(0,height,-1.8)),at:1.18,door:door))
            }
        }
        print("Paired contact, hysteresis, cooldown, dropped tracking, paths passed",checks)
    }
    static func walk(_ floor: Promenade) {
        var p=Press()
        for i in 0...20 { p.update(0.012,at:Double(i)/60) }
        precondition(!p.held(at:0.34))
        p.update(0.05,at:0.35)
        for i in 0...16 {
            let t=0.36+Double(i)/60
            p.update(0.013,at:t)
            precondition(p.held(at:t) == (i>=14))
        }
        precondition(p.held(at:0.66) && !p.held(at:0.76))
        p.update(0.02,at:0.79)
        precondition(!p.held(at:0.79))
        p.update(0.044,at:0.86)
        for i in 0...25 { p.update(0.016,at:0.90+Double(i)/60) }
        precondition(p.held(at:1.32))
        p.update(0.034,at:1.33)
        precondition(!p.held(at:1.33))
        p.update(nil,at:1.34)
        var cases=0
        precondition(Vantage.allCases.filter(\.fixedLookout) == [.quarry,.pier])
        // The two fixed cameras look over a basin and are never walk origins.
        for marker in Vantage.allCases where !marker.fixedLookout {
            // The closest paving slab to the original west tower camera in the
            // new, dry state is a fallen 42 cm facing, 1.92 m away.
            precondition(floor.room(marker.eye) > (marker == .tower ? 1.85 : 2.1))
            for i in 0..<90 {
                let a=Float(i)*tau/90
                var q=marker.eye
                for _ in 0..<650 {
                    let d=floor.permitted(at:q,heading:XYZ(sin(a),-0.19,cos(a)),step:0.049)
                    precondition(d.y==0 && simd_length(d)<=0.04901)
                    q+=d
                    precondition(floor.room(q)>=0.536)
                }
                cases+=1
            }
        }
        for rate in [30,45,60,90,96,120] {
            for orientation in 0..<16 {
                let angle=Float(orientation)*tau/16
                let axis=XYZ(sin(angle),0,cos(angle))
                let eye=XYZ(1.34,1.62,-2.72)
                let start=ViewBase(eye:eye,look:axis)
                var gate=WaterDoor(base:start)
                // Re-arm close to the surface, including positions where a fresh physical
                // threshold has lost its 16 cm lead-in. Never cross on a zero/stale step.
                for gap: Float in [0.152,0.047,0.011,0.001] {
                    var rested=WaterDoor(base:start,distance:gap)
                    var resume=WalkDrive()
                    precondition(resume.integrate(held:true,dt:0.4,reduced:false)==0)
                    precondition(rested.stride(at:eye,forward:axis,distance:0)==nil)
                    precondition(rested.stride(at:eye,forward:-axis,distance:0.05)==nil)
                    precondition(rested.stride(at:eye + start.yaw.act(XYZ(1.2,0,0)),forward:axis,distance:0.05)==nil)
                    var arrived=false
                    for _ in 0..<rate*2 {
                        let step=resume.integrate(held:true,dt:1/Float(rate),reduced:orientation%2==0)
                        guard let next=rested.stride(at:eye,forward:axis,distance:step) else { preconditionFailure() }
                        rested=next.door
                        if next.enters { arrived=true; break }
                    }
                    precondition(arrived)
                }
                var threshold=Threshold(), drive=WalkDrive(), hits=0
                let initial=start.foot - start.yaw.act(Vantage.axis.eye)
                var courtyard=initial
                var distance: Float=0
                for j in 0..<(rate*4) {
                    let t=Double(j)/Double(rate)
                    let amount=drive.integrate(held:t>0.35 && t<3.4,dt:1/Float(rate),reduced:false)
                    if t>=3.4 { precondition(amount==0 && drive.speed==0) }
                    let delta=axis*amount
                    courtyard-=delta; distance+=amount
                    gate=gate.translated(by:-delta)
                    precondition(simd_distance(courtyard,gate.base.foot - start.yaw.act(Vantage.axis.eye))<0.0004)
                    if threshold.sample(eye,at:t,door:gate) { hits+=1; precondition(distance>=1.819 && distance<1.87) }
                }
                precondition(hits==1 && (3.54...3.74).contains(distance))
            }
        }
        print("Hold, stop, clearance",cases,"walk directions and 96 continuous and 384 resumed virtual crossings passed")
    }
    static func main() throws {
        input()
        let art = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        hands()
        try rigid(art)
        walk(try Promenade(art.appendingPathComponent("Paths.grid")))
        let out = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let names = try FileManager.default.contentsOfDirectory(at:art,includingPropertiesForKeys:nil).filter { $0.pathExtension == "wtr" }
        var total = 0
        for url in names {
            let model = try ArchiveMesh(url:url)
            let mesh = model.unpack()
            precondition(mesh.valid() && mesh.vertices.allSatisfy { simd_reduce_min($0.p - model.low) >= 0 && simd_reduce_min(model.high - $0.p) >= 0 })
            total += mesh.indices.count/3
        }
        print("Buffers",names.count,"triangles",total)
        let flows = try Works.read(art)
        let maxDifference = flows.jets.map { simd_distance($0.end, $0.flight($0.duration).p) }.max()!
        print("Nozzles",flows.jets.count,"Spillways",flows.weirs.count,"Largest discrepancy at contact (metres)",maxDifference)
        var streams = Fountains(flows), mirror = Mirror(try ArchiveMesh(url:art.appendingPathComponent("Pond.wtr")).unpack())
        var ring = Spring(), lift = ThreadOfLight()
        var dt: [Double] = []
        let observer = XYZ(0,1.62,17.6)
        var energy: Float = 0
        for n in 0..<154 {
            let t = Float(n)/24
            let before = Date.timeIntervalSinceReferenceDate
            streams.sample(t,eye:observer)
            mirror.sample(t,eye:observer)
            ring.sample(t,size:SIMD2(1.08,1.24))
            lift.sample(t,from:XYZ(0.25,1.1,0.32),to:XYZ(0,1.2,-1.32))
            dt.append((Date.timeIntervalSinceReferenceDate-before)*1000)
            energy += streams.s.vertices[123].x + mirror.s.vertices[24].y + ring.s.vertices[801].z + lift.s.vertices[134].z
            if n%10 == 0 { precondition(streams.s.valid() && mirror.s.valid() && ring.s.valid() && lift.s.valid()) }
            if [17,23,36,68].contains(n) { try ring.s.export(out.appendingPathComponent("Circle\(n).wtr")) }
        }
        print("CPU sample ms median/p95 incl water, reflection, 3D rim and light braid",dt.sorted()[77],dt.sorted()[146],"check",energy)
        print("Water vertices",streams.s.count,"triangles",streams.s.indices.count/3,"rim triangles",ring.s.indices.count/3)
        for v in Vantage.allCases {
            let eye = v.eye + XYZ(0,1.62,0)
            let t: Float = 5.272
            streams.sample(t, eye:eye)
            mirror.sample(t, eye:eye)
            try streams.s.export(out.appendingPathComponent("Spring-\(v.id).wtr"))
            try mirror.s.export(out.appendingPathComponent("Pool-\(v.id).wtr"))
        }
        precondition(ring.glow.valid() && ring.paint.valid() && lift.tip.valid())
        for i in [9,14,24,36,84,102,144] {
            let t = Float(i)/24
            ring.sample(t,size:SIMD2(0.90,1.23),distance:max(0,1.80-0.020*Float(max(0,i-78))))
            try ring.s.export(out.appendingPathComponent("Portal\(i).wtr"))
            try ring.paint.export(out.appendingPathComponent("Paint\(i).wtr"))
            try ring.glow.export(out.appendingPathComponent("Glow\(i).wtr"))
        }
        print("OK")
    }
}
