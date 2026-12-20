#if DEBUG
import simd
import Foundation
/// A kinematic finger chain used only by the simulator and the host-side tests.
enum PalmFixture {
    static func shape(_ q:Float, palm:XYZ=XYZ(0,-0.17,-0.37), scale:Float=1, angle:Float=0, fingers:[Float]?=nil,hide:Int = -1, tips:Bool=true)->HandShape {
        let r=simd_quatf(angle:angle,axis:unit(XYZ(0.72,0.213,0.71)))
        let w=palm-r.act(XYZ(0,0.038,0)*scale)
        let arcs=(0..<4).map { k -> DigitArc in
            if k==hide { return DigitArc(base:nil,pip:nil,dip:nil,tip:nil) }
            let bend=fingers?[k] ?? q
            func link(_ l:Float,_ a:Float)->XYZ {
                let ang=bend*a*Float.pi/180
                return XYZ(0,l*cos(ang),l*sin(ang))
            }
            func p(_ v:XYZ)->XYZ { w+r.act(v*scale) }
            let a=XYZ(Float(k)*0.019-0.027,0.080-0.003*Float(k),0)
            let b=a+link(0.038,72)
            let c=b+link(0.026,166)
            let d=c+link(0.021,235)
            return DigitArc(base:p(a),pip:p(b),dip:p(c),tip:tips ? p(d):nil)
        }
        return HandShape(arcs:arcs,wrist:w,palm:palm)
    }
}
#endif
