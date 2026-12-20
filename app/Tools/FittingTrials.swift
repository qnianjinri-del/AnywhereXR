import Foundation
import simd

@main enum FittingTrials {
    static func main() throws {
        var rows=[Float]()
        let x=XYZ(1,0,0),y=XYZ(0,1,0),z=XYZ(0,0,1)
        var poses=0
        for pitch:Float in [-0.395,-0.191,0,0.24,0.394] {
            for yaw:Float in [-0.617,-0.3,0,0.31,0.614] {
                let view=HelmetFitting.bearing.inverse*simd_quatf(angle:yaw,axis:y)*simd_quatf(angle:pitch,axis:x)
                for i in 0...164 {
                    let fit=HelmetFitting(t:Float(i)/200)
                    if !fit.visible { continue }
                    precondition(fit.beside)
                    let nose=fit.orientation.act(-x)
                    precondition(nose.z < -0.30, "chin facing wearer")
                    if fit.t>0.58 {
                        precondition(nose.z < -0.92, "helmet must face the road at handoff")
                        precondition(fit.position.y>0.108, "do not pass solid shell through eye point")
                    }
                    let q=view*fit.orientation
                    let center=HelmetFitting.eye+view.act(fit.position)
                    for j in 0..<2 {
                        let rot=j==0 ? q:q*fit.shield
                        let p=j==0 ? center:center+q.act(fit.pin-fit.shield.act(fit.pin))
                        rows.append(contentsOf:[Float(j),fit.t,pitch,yaw])
                        for a in [rot.act(x),rot.act(y),rot.act(z),p] {rows.append(contentsOf:[a.x,a.y,a.z])}
                    }
                    poses+=1
                }
            }
        }
        let file=URL(fileURLWithPath:CommandLine.arguments[1])
        try rows.withUnsafeBytes { try Data($0).write(to:file,options:.atomic) }
        print("Full-size helmet and hinged visor",poses,"placements")
    }
}
