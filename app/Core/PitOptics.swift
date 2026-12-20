import Foundation
import simd

/// Optical centre of each shell and the calibrated frustum of its reflection capture.
/// The static reflected room is sampled with a ray computed from the live viewpoint.
/// This is one head-centre approximation, not a second pair of stereo render passes.
struct PitOptics {
    private let normal,axisX,axisY,prism:XYZ
    private let lensZ,lensX,lensY:XYZ
    let center:XYZ
    let nx=27,ny=11
    init(side s:Float) {
        let n=XYZ(-s*sin(0.289)*cos(0.07),sin(0.07),cos(0.289)*cos(0.07))
        normal=n
        // Optical wedge behind the clear cover. Raise the view over the rear
        // slick while leaving a small slice of the outside tyre as a reference.
        prism=unit(n+XYZ(-s*0.042,-0.038,0))
        axisX=unit(simd_cross(up,n))
        axisY=unit(simd_cross(n,axisX))
        center=XYZ(.init(0.569)*s,0.721,-0.585)+n*0.0481
        let o=unit(XYZ(s*0.112,-0.071,0.963))
        lensZ=o;lensX=unit(simd_cross(o,up));lensY=unit(simd_cross(lensX,o))
    }
    func image(from eye:XYZ,into surface:inout Surface)->Float {
        if surface.vertices.isEmpty {
            surface.pad(nx*ny)
            for i in 0..<(ny-1) {
                for j in 0..<(nx-1){
                    let a=i*nx+j
                    surface.quad(a,a+1,a+1+nx,a+nx)
                }
            }
        }
        var margin:Float=1
        for i in 0..<ny {
            let v=Float(i)*2/Float(ny-1)-1
            let inset:Float=0.01423*pow(v,8)
            for j in 0..<nx {
                let u=Float(j)*2/Float(nx-1)-1
                let e=axisX*(u*(0.1004-inset))+axisY*(v*0.0248)
                let p=center+e+normal*(0.0018*(1-u*u))
                let ray=unit(p-eye)
                let n=unit(prism+e*1.035)
                let d=ray-n*(2*simd_dot(n,ray))
                let depth=simd_dot(d,lensZ)
                let k:Float=(21.0/36.0)/max(0.15,depth)
                let a=0.5+k*simd_dot(d,lensX)
                let b=0.5+k*simd_dot(d,lensY)*Float(1664.0/1152.0)
                margin=min(margin,min(depth,min(min(a,b),min(1-a,1-b))))
                surface.vertices[i*nx+j]=Vertex(p,min(0.996,max(0.004,a)),min(0.996,max(0.004,b)))
            }
        }
        return margin
    }
}
