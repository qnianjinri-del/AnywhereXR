import Foundation
import simd
@main enum MotionTest {
    struct Doc:Decodable {let groups:[PartFlight]}
    static func main() throws {
        let file=URL(fileURLWithPath:CommandLine.arguments[1])
        let doc=try JSONDecoder().decode(Doc.self,from:Data(contentsOf:file))
        let selected=doc.groups.compactMap { r -> (PartFlight,PowerStroke.Actuator)? in
            guard let a=PowerStroke.Actuator(r.name) else {return nil}
            return (r,a)
        }
        var n=0
        func ok(_ yes:Bool,_ line:Int=#line) {precondition(yes,"constraint \(line)");n+=1}
        ok(selected.count==59)
        var top=Array(repeating:Float(-1),count:6),bottom=Array(repeating:Float(1),count:6)
        var firing=[String]()
        for i in 0...7200 {
            let angle=Float(i)*(Float.pi/1800)
            let states=PowerStroke.cylinders.map{$0.stroke(angle)}
            var notes=0
            for (j,q) in states.enumerated() {
                let cyl=PowerStroke.cylinders[j]
                top[j]=max(top[j],q.height)
                bottom[j]=min(bottom[j],q.height)
                ok(abs(simd_distance(q.wrist,q.pin)-0.112)<0.000001)
                ok(abs(simd_distance(q.pin,cyl.bearing)-0.02652)<0.000001)
                ok(abs(simd_dot(q.wrist-cyl.bearing,cyl.tangent))<0.000001)
                ok(q.height+0.0232+max(q.exhaust,q.admission)<0.1639)
                if abs(angle-cyl.fire)<0.0001 {
                    ok(q.height>0.138515)
                    firing.append(cyl.id)
                }
                if q.spark>0.001 {notes+=1}
            }
            ok(notes<=1)
            for (r,a) in selected {
                let (pos,q)=a.at(angle,states:states,pivot:r.origin)
                ok(finite3(pos) && abs(q.length-1)<0.0001)
                if case .rod(let j)=a {
                    let base=PowerStroke.datum[j]
                    ok(simd_distance(q.act(base.pin-r.origin)+pos,states[j].pin)<0.000002)
                    ok(simd_distance(q.act(base.wrist-r.origin)+pos,states[j].wrist)<0.000002)
                }
                if case .slider(let j)=a {
                    ok(simd_distance(r.origin,PowerStroke.datum[j].wrist)<0.000002)
                }
            }
        }
        for i in 0..<6 {ok(abs(top[i]-bottom[i]-0.05304)<0.000001)}
        ok(firing.count==6)
        print(n,"checks, six cylinders, 0.1 degree increments and 53.04 mm stroke, displayed order",firing.joined(separator:" / "))
    }
}
