import Foundation
import simd

@main enum RainChecks {
    static func main() {
        var layer=Shower()
        precondition(layer.mesh.count==Shower.count*4)
        precondition(layer.mesh.indices.count==Shower.count*6)
        var points=0,landings=0,air=0
        var last=[XYZ](repeating:XYZ.zero,count:Shower.count)
        var total:Double=0
        for i in 0...1380 {
            let t=i<=1368 ? Float(i)/90:Float(i)*231
            let start=ProcessInfo.processInfo.systemUptime
            layer.update(t)
            total += ProcessInfo.processInfo.systemUptime - start
            precondition(layer.mesh.valid())
            for j in 0..<Shower.count {
                let v=layer.mesh.vertices[4*j],w=layer.mesh.vertices[4*j+2]
                let p=(v.p+w.p)/2
                let streak=w.v>0.99 && w.u<0.25
                if streak {air+=1}
                precondition(p.z < -8.75 && p.z > -30.4 && abs(p.x)<3.69)
                precondition(p.y > -0.008 && p.y < 5.28)
                precondition(v.u>0 && w.u<1 && v.v>0 && w.v<1 && v.u<w.u && v.v<w.v)
                if i>0 && i<=1368 {
                    let a=last[j]
                    if !streak && a.y>0 {
                        precondition(length(a-p)<0.171)
                        landings+=1
                    }
                    if streak && a.y>0 { precondition(a.y>p.y && a.y-p.y<0.14) }
                }
                last[j]=p
                points+=1
            }
        }
        precondition(air>900000 && landings>12500)
        layer.update(.nan);layer.update(.infinity)
        precondition(layer.mesh.valid())
        print("PASS",points,"samples",landings,"impacts, CPU ms per mesh only",total*1000/1381)
    }
}
