import Foundation
import simd

@main enum TestDetail {
    struct Block:Decodable {
        var low:[Float],high:[Float]
        let at:Int,vertices:Int
        func point(_ a:[Float])->XYZ {XYZ(a[0],a[1],a[2])}
    }
    struct Doc:Decodable {let groups:[PartFlight],surfaces:[Block]}
    static func main() throws {
        func url(_ i:Int)->URL {URL(fileURLWithPath:CommandLine.arguments[i])}
        func test(_ valid:Bool,line:Int=#line) {
            if !valid {
                FileHandle.standardError.write(Data("detail check failed at line \(line)\n".utf8))
                exit(1)
            }
        }
        let pack=try JSONDecoder().decode(Doc.self,from:Data(contentsOf:url(1)))
        let mesh=try Data(contentsOf:url(2),options:[.mappedIfSafe])
        var boxes=[String:DetailRig.Box]()
        let slots=DetailGroup.allCases.flatMap{$0.flights.map(\.key)}
        let keys=Set(slots)
        test(keys.count==slots.count)
        var n=0,poses=0,contacts=0
        let x=XYZ(1,0,0)
        var motion=[Float]()
        var rows=["group,name,dx,dy,dz,t0,t1,scale"]
        mesh.withUnsafeBytes { (data:UnsafeRawBufferPointer) ->Void in
            for (r,b) in zip(pack.groups,pack.surfaces) where keys.contains(r.name) {
                let lo=b.point(b.low),hi=b.point(b.high)
                for i in 0..<b.vertices {
                    let k=b.at+32*i
                    let px=data.loadUnaligned(fromByteOffset:k,as:Float.self)
                    let py=data.loadUnaligned(fromByteOffset:k+4,as:Float.self)
                    let pz=data.loadUnaligned(fromByteOffset:k+8,as:Float.self)
                    let v=XYZ(px,py,pz)
                    test(finite3(v) && (v-lo).min() > -0.004 && (hi-v).min() > -0.004)
                    n+=1
                }
                boxes[r.name]=DetailRig.Box(low:lo+r.origin-XYZ(repeating:0.004),high:hi+r.origin+XYZ(repeating:0.004))
            }
        }
        let eye=PitView.engine.eye
        var nearest:Float=99,span:Float=0
        test(boxes.count==keys.count)
        for id in DetailGroup.allCases {
            let rig=DetailRig(id,boxes:boxes)!
            test(id.neighbour(-1).neighbour(1)==id && id.neighbour(10)==id)
            for part in rig.layout {
                test(part.begin<part.end && part.begin>=0 && part.end<=1)
                test(simd_length(part.offset(0))<1e-6 && simd_length(part.offset(1)-part.by)<1e-6)
                rows.append("\(id.rawValue),\(part.key),\(part.by.x),\(part.by.y),\(part.by.z),\(part.begin),\(part.end),\(rig.scale)")
                for k in 0...240 {
                    let delta=part.offset(Float(k)/240)
                    motion += [delta.x,delta.y,delta.z]
                }
                let corners=boxes[part.key]!.corners
                for i in 0...180 {
                    let a=Float(i)/180
                    let rot=rig.turn(a*8,.pi*0.46*sin(8*a))
                    for corner in corners {
                        let v=rot.act((corner+part.offset(a)-rig.focus)*rig.scale)
                        let q=v+DetailRig.centre
                        span=max(span,simd_length(v))
                        test(q.y>0.6 && finite3(q))
                        for shift:Float in [-0.038,0.038] {
                            let gap=simd_distance(q,eye+DetailRig.facing.act(x*shift))
                            nearest=min(nearest,gap)
                            test(gap>0.62)
                            poses+=1
                        }
                    }
                }
            }
        }
        test(span<=DetailRig.radius+0.0001 && n>10000 && poses>150000)
        if CommandLine.arguments.count>=4 {
            let dst=url(3).deletingLastPathComponent().appendingPathComponent("detail-motion.f32")
            try motion.withUnsafeBytes {try Data($0).write(to:dst,options:.atomic)}
            try (rows.joined(separator:"\n")+"\n").write(to:url(3),atomically:true,encoding:.utf8)
        }
        for rate in [24,30,45,60,72,90,96,120] {
            let dt=1/Float(rate)
            for axis in [x,XYZ(0,0,-1),unit(XYZ(0.33,0,0.92),fallback:x)] {
                var s=ServiceHands()
                s.restDetail()
                var now:Double=10
                func feed(_ left:Bool,_ r:Bool,_ gap:Float,_ height:Float=0,_ disabled:Bool=false) {
                    now+=Double(dt)
                    let c=XYZ(-0.12,1.14,-0.43)
                    for hand in [false,true] {
                        let point=c+axis*(hand ? gap:-gap)+up*height
                        s.sample(right:hand,gap:(hand ? r:left) ? 0.011:0.06,point:point,at:now)
                    }
                    let f=s.evaluate(.detail,at:now,dt:dt,horizontal:axis,enabled:!disabled)
                    test(!f.open && s.opening>=0 && s.opening<=1)
                    contacts+=1
                }
                for opening in [true,false] {
                    let start:Float=opening ? 0.125:0.29
                    for _ in 0..<rate {feed(false,false,start)}
                    for k in 0..<2*rate {
                        let u=smooth(0.29,1.16,Float(k)*dt)
                        feed(true,true,start+(opening ? 0.165:-0.165)*u)
                    }
                    for _ in 0..<rate {feed(false,false,start)}
                    test(abs(s.opening-(opening ? 1:0))<0.002 && abs(s.angle)<0.001)
                }
                // A discontinuity of more than 161 mm is a real tracking
                // break and must not cause motion until the hand opens again.
                feed(false,true,0.07)
                test(abs(s.angle)<0.001 && s.opening==0)
                for _ in 0..<rate/3 {feed(false,false,0.129)}
                for k in 0..<2*rate {
                    let x=smooth(0.37,1.49,Float(k)*dt)
                    feed(false,true,0.129+x*0.189,x*0.132)
                }
                test(abs(s.angle)>1 && abs(s.tilt)>0.49 && s.opening==0)
                s.release()
                let saved=s.angle
                for _ in 0..<rate { feed(true,true,0.34,0.9,true) }
                test(s.angle==saved && s.opening==0)
                s.detailButton(1)
                for _ in 0..<2*rate { feed(false,false,0.2,0,true) }
                test(s.opening==1)
                s.detailButton(0)
                for _ in 0..<2*rate { feed(false,false,0.2,0,true) }
                test(s.opening==0)
            }
        }
        print("Inspection modules",DetailGroup.allCases.count,"unique original assemblies",keys.count,"verified vertices",n)
        print("Stereo orientations and positions",poses,"min eye clearance",nearest,"m, radius",span)
        print("Gesture frames",contacts,"24 to 120 Hz, turn, pitch, split, reverse, release, buttons without tracking")
    }
}
