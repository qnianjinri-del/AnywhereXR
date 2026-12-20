import Foundation
import simd

/// Runs natively without ARKit or RealityKit. Test the same byte stream consumed by
/// the device, not just the source generator. Distances are in metres.
@main enum Inspection {
    static func edge(_ p:XYZ,_ a:XYZ,_ b:XYZ)->Float {
        let d=b-a
        let u=sat(simd_dot(p-a,d)/max(1.0e-12,simd_length_squared(d)))
        return simd_distance(p,a+u*d)
    }
    static func distance(_ data:Data,_ block:PitArchive.Block,_ eye:XYZ)->Float {
        data.withUnsafeBytes { raw in
            let idx=UnsafeRawBufferPointer(rebasing:raw[block.vEnd..<block.limit]).bindMemory(to:UInt32.self)
            let xy=UnsafeRawBufferPointer(rebasing:raw[block.at..<block.vEnd]).bindMemory(to:Float.self)
            var best:Float=1000
            func pt(_ i:Int)->XYZ {
                let j=Int(idx[i])*8
                return XYZ(xy[j],xy[j+1],xy[j+2])
            }
            for j in stride(from:0,to:block.elements,by:3) {
                let a=pt(j),b=pt(j+1),c=pt(j+2)
                let ab=b-a,bc=c-b,ca=a-c
                let n=simd_cross(ab,c-a)
                let nn=simd_length_squared(n)
                if nn>1.0e-20 &&
                    simd_dot(simd_cross(ab,eye-a),n)>=0 &&
                    simd_dot(simd_cross(bc,eye-b),n)>=0 &&
                    simd_dot(simd_cross(ca,eye-c),n)>=0 {
                    best=min(best,abs(simd_dot(eye-a,n))/sqrt(nn))
                } else { best=min(best,edge(eye,a,b),edge(eye,b,c),edge(eye,c,a)) }
            }
            return best
        }
    }
    static func main() throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        let pack=try PitArchive(root)
        var count=0
        func check(_ v: Bool,_ reason:String) {
            if !v {print("FAIL",reason); exit(3)}
            count+=1
        }
        var closest=[PitView: Float]()
        var names=[PitView:String]()
        var worst:Float=0
        var triangles=0
        let angles:[Float]=[-0.97,0,0.97]
        for (g,b) in zip(pack.spec.groups,pack.spec.surfaces) {
            let lo=b.minimum,hi=b.maximum
            triangles+=b.elements/3
            var corners=[XYZ]()
            for i in 0..<8 {
                corners.append(XYZ(i&1>0 ? lo.x:hi.x,i&2>0 ? lo.y:hi.y,i&4>0 ? lo.z:hi.z))
            }
            pack.data.withUnsafeBytes { src in
                let st=UnsafeRawBufferPointer(rebasing:src[b.at..<b.vEnd]).bindMemory(to:Float.self)
                for i in 0..<b.vertices {
                    let j=i*8
                    let p=XYZ(st[j],st[j+1],st[j+2])
                    let n=XYZ(st[j+3],st[j+4],st[j+5])
                    check(finite3(p) && finite3(n) && st[j+6].isFinite && st[j+7].isFinite,"finite")
                    check(simd_length(n)>0.93 && simd_length(n)<1.07,g.name+" normals")
                    check(simd_reduce_min(p-lo) > -1e-5 && simd_reduce_min(hi-p) > -1e-5,"bounds")
                }
            }
            if let a=b.basisAt {
                pack.data.withUnsafeBytes { block in
                    pack.basis.withUnsafeBytes { bytes in
                        let raw=UnsafeRawBufferPointer(rebasing:block[b.at..<b.vEnd]).bindMemory(to:Float.self)
                        let values=UnsafeRawBufferPointer(rebasing:bytes[a..<(a+b.vertices*24)]).bindMemory(to:Float.self)
                        for k in 0..<b.vertices {
                            let j=6*k,r=8*k
                            let t=XYZ(values[j],values[j+1],values[j+2])
                            let bit=XYZ(values[j+3],values[j+4],values[j+5])
                            let n=XYZ(raw[r+3],raw[r+4],raw[r+5])
                            check(abs(abs(simd_dot(n,simd_cross(t,bit)))-1)<0.002,"tangent basis "+g.name)
                        }
                    }
                }
            }
            if ["visor","lamp","tool","meter","dial"].contains(g.lane){continue}
            for frame in 0...360 {
                let u=Float(frame)/360
                let active=["wheel","car","steer"].contains(g.lane)
                let q=g.pose(active ? u:1)
                check(finite3(q.0) && abs(simd_length(q.1.vector)-1)<0.0001,"unit")
                if active {
                    for dir:Float in [-1,1] {
                        let a=AssemblyPace.step(u,dir/60,rim:g.lane=="wheel")
                        worst=max(worst,simd_distance(q.0,g.pose(a).0))
                        if g.lane=="wheel" {
                            let b=AssemblyPace.step(u,dir/60)
                            let x=g.pose(sat((u-0.434)/0.438)).0
                            let y=g.pose(sat((b-0.434)/0.438)).0
                            worst=max(worst,simd_distance(x,y))
                        }
                    }
                }
                if frame==360 {check(q.0==g.origin && q.1.real==1,g.name+" end")}
                if frame==360 || (frame<360 && active) {
                    for point in PitView.allCases {
                        if (point == .cockpit || point == .chase) && frame<360 {continue}
                        // The rig and world use different spaces. Once the car
                        // departs, the room itself moves away. A separate route
                        // test sweeps the stereo pair against outdoor geometry.
                        let onCar=active || ["Wings","Axles","Finish","Under","Cell","Console","Crankset","Heads","Sonic","Hybrid","Shift"].contains(g.family)
                        if !onCar && (point == .chase || point == .display || point == .engine) {continue}

                        for x:Float in [-0.037,0.037] {
                            for angle in g.lane=="steer" && point == .cockpit ? angles:[Float(0)] {
                                let dir=q.1*simd_quatf(angle:angle,axis:XYZ(0,0.394019,0.919102))
                                let eye=point.eye+point.bearing.inverse.act(XYZ(x,0,0))
                                let p=dir.inverse.act(eye-q.0)
                                let bound=simd_distance(p,simd_clamp(p,lo,hi))
                                // A halo's box covers a large volume of air. Test the
                                // indexed triangles if the broad phase could limit the result.
                                if bound>=(closest[point] ?? 1000){continue}
                                let nearest=distance(pack.data,b,p)
                                if nearest<(closest[point] ?? 100) {
                                    closest[point]=nearest;names[point]=g.name
                                }
                            }
                        }
                    }
                }
                if g.name.hasSuffix("Rim") || g.name.hasSuffix("Slick") {
                    if abs(q.0.x-g.origin.x)<0.19 {
                        check(abs(q.0.y-g.origin.y)<0.0001 && abs(q.0.z-g.origin.z)<0.0001,g.name+" centreline")
                    }
                }
            }
        }
        for point in PitView.allCases {
            print("moving assemblies",point.rawValue,closest[point] ?? -1,names[point] ?? "")
            check((closest[point] ?? 0) > (point == .cockpit ? 0.09:0.29),"eye bounds "+point.rawValue)
        }
        print("maximum centre shift at dt = 1/60 s",worst)
        check(triangles>3700000 && worst<0.04,"triangle or translation")
        let run=PitRun()
        for p in PitView.allCases where ![.cockpit,.chase,.display,.engine].contains(p) {
            let initial=PitAisle.room(p.eye,assembled:false)
            print("access",p.rawValue,initial)
            check(initial>0.17,"access room "+p.rawValue)
            for j in 0..<41 {
                var eye=p.eye
                let k=Float(j)*tau/41
                for _ in 0..<285 {
                    let d=PitAisle.permitted(at:eye,heading:XYZ(sin(k),0,cos(k)),step:0.038,run:run)
                    if d == .zero { break }
                    eye+=d
                    check(PitAisle.room(eye,assembled:false)>=min(initial,0.389),"aisle collision")
                }
            }
        }
        for side:Float in [-1,1] {
            let glass=PitOptics(side:side)
            var face=Surface(),worst=Float(1)
            for i in -5...5 {
                for j in -4...4 {for k in -4...4 {
                    let base=PitView.cockpit.eye
                    let margin=glass.image(from:base+XYZ(Float(i),Float(j),Float(k))*0.026,into:&face)
                    worst=min(worst,margin)
                    check(margin>0.002 && face.valid(),"rear mirror projection")
                }}
            }
            print("Mirror",side,"frustum clearance",worst)
        }
        var route:PortOfCall?
        for _ in 0..<100 {
            let r=NavigationMode.explore.choose(after:route)
            check(r != route,"no repeated route")
            route=r
        }
        print("PASS",count,"assertions",triangles,"triangles",pack.spec.groups.count,"nodes, maximum translation step",worst)
    }
}
