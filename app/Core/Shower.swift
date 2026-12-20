import Foundation
import simd

/// Sparse, individually tracked rain highlights outside the dry workshop.
/// Each particle owns a fixed quad. On reaching its exact landing point
/// that same quad becomes a wavelet tangent to the pavement. No HUD plane.
struct Shower {
    struct Seed {
        var cycle:Float
        var offset:Float
        var speed:Float
        var gauge:Float
        var cross:Float
        var travel:Float
        var life:Float
        var key:UInt32
    }
    static let count=1224
    private var drops=[Seed]()
    private(set) var mesh=Surface()
    private static func random(_ k:UInt32)->Float {
        var v=k
        v ^= v>>16; v &*= 0x7feb352d
        v ^= v>>15; v &*= 0x846ca68b
        v ^= v>>16
        return Float(v & 0xffffff)*(1.0/16777216.0)
    }
    init() {
        drops.reserveCapacity(Self.count)
        _=mesh.pad(Self.count*4)
        for i in 0..<Self.count {
            let k=UInt32(i)&*237871 &+ 91841
            let speed:Float=4.7+Self.random(k)*2.6
            let life:Float=0.213+0.14*Self.random(k+1)
            let cycle:Float=5.12/speed+life
            let size:Float=0.005+0.011*Self.random(k+4)
            let slope:Float=0.046+Self.random(k+6)*0.051
            drops.append(Seed(cycle:cycle,offset:Self.random(k+2)*cycle,speed:speed,gauge:size,
                              cross:slope,travel:0.010+0.012*Self.random(k+7),life:life,key:k))
            let j=i*4
            mesh.quad(j,j+1,j+2,j+3)
        }
        update(0)
    }
    mutating func update(_ seconds:Float) {
        guard seconds.isFinite else {return}
        let t=max(0,seconds.truncatingRemainder(dividingBy:36000))
        // A gust remains a small lateral shear, never a jump at impact.
        let bend:Float=0.017*sin(t*1.89)+0.006*cos(t*3.53)
        mesh.vertices.withUnsafeMutableBufferPointer{ out in
            for i in drops.indices {
                let d=drops[i]
                let a=t+d.offset
                let cycle=floor(a/d.cycle)
                let key=d.key &+ (UInt32(cycle) &* 0x1c2e81bb)
                let dt=a-cycle*d.cycle
                let life=dt-(d.cycle-d.life)
                let x=Self.random(key+0)*5.87-2.935
                let s=Self.random(key &+ 28457)
                var z:Float = -9.13-s*(11.14+9.82*s)
                // Leave a rain shadow for the suspended lights and timing bridge.
                if z < -15.22 && z > -16.88 {z-=1.68}
                let j=i*4
                let p:XYZ,b:XYZ,c:XYZ
                let u0:Float,u1:Float,v0:Float,v1:Float
                if life<0 {
                    let h=max(0.001,-life*d.speed)
                    let r=min(h*0.47,d.speed*d.travel*0.5)
                    let k=d.cross+bend
                    let reach=z+12.08
                    let rim=2.94-abs(x)
                    let f:Float=1/(1+0.064*reach*reach+0.54*rim*rim)
                    let h1=h+r
                    let w=d.gauge*(0.41+1.15*f)*smooth(0,0.29,5.13-h)
                    p=XYZ(x-k*h1,h1-0.003,z+0.034*h1)
                    b=XYZ(w,0,0)
                    c=XYZ(-r*k,r,r*0.034)
                    u0=0.003;u1=0.247;v0=0.753;v1=0.997
                } else {
                    let v=sat(life/d.life)
                    let r:Float=(0.012+0.126*(1-(1-v)*(1-v)))*(0.85+12*d.gauge)
                    let glint:Float=1-smooth(0.26,1,v)
                    // Most contacts disperse in the rough tarmac. A fraction
                    // produce two visible glints in water collecting by the line.
                    let width=(i%3==0 || abs(x)>2.055) ? r : 0
                    p=XYZ(x,-0.0034,z)
                    b=XYZ(width,0,0)
                    c=XYZ(0,0,width)
                    let k=1+Int(((1-glint)*14).rounded())
                    let u=Float(k%4)*0.25
                    // Prop uses the same UV convention as the mesh archive:
                    // texture row zero maps to v=1.
                    let top:Float=1-Float(k/4)*0.25
                    u0=u+0.003;u1=u+0.247
                    v0=top-0.247;v1=top-0.003
                }
                out[j]=Vertex(p-b-c,u0,v0)
                out[j+1]=Vertex(p+b-c,u1,v0)
                out[j+2]=Vertex(p+b+c,u1,v1)
                out[j+3]=Vertex(p-b+c,u0,v1)
            }
        }
    }
}
