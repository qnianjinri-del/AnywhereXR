import Foundation
import simd

/// A relief surface forms a dented oval shell. Its radial inner boundary retracts
/// continuously as the viewer approaches the portal. Liquid curls and spray sit
/// above it at different depths, with the live stereo world visible through the hole.
struct Spring {
    let rings = 43, segments = 184, arms = 29, steps = 47, lanes = 4, sparks = 263
    let particles: Int
    var s = Surface()
    var paint = Surface()
    var glow = Surface()

    init() {
        s.patch(rings,segments+1,closed:false)
        for _ in 0..<arms { paint.patch(steps,lanes,closed:false) }
        particles = paint.count
        for _ in 0..<sparks { paint.lozenge() }
        for _ in 0..<2 { glow.patch(segments+1,7,closed:false) }
    }
    static func radius(_ t: Float) -> Float {
        let rise = smooth(0.27,0.93,t)
        return rise * (1 + 0.052*sin(smooth(0.59,1.12,t)*Float.pi))
    }
    static func pupil(_ t: Float, distance: Float = 1.8) -> Float {
        let peek = 0.59*smooth(2.03,3.82,t)
        let approach = smooth(1.67,0.47,distance)
        return (peek+(1-peek)*approach)*smooth(0.34,0.83,t)
    }
    // Aim the first glimpse at the fountain. The outside of the door remains planted.
    // The offset collapses as the opening expands around the arriving visitor.
    static func offset(_ t: Float, distance: Float, height: Float) -> Float {
        let open = pupil(t,distance:distance)
        let permitted = max(0,0.928-0.965*open)
        return min(permitted,max(0,min(0.352,height)))*smooth(0.05,0.52,open)
    }
    mutating func sample(_ time: Float, size: SIMD2<Float>, reduced: Bool = false, distance: Float = 1.8, gazeHeight: Float = 0.34) {
        let t = reduced ? time*0.21 : time
        let open = Self.pupil(time,distance:distance)
        let scale = Self.radius(time)
        let inner: Float = 0.86*open
        let rise = Self.offset(time,distance:distance,height:gazeHeight)
        let rx = size.x*scale, ry = size.y*scale
        let spin = 1.52*smooth(0.27,1.25,t)+0.58*t
        let ca = 0.49*t
        @inline(__always) func lip(_ a: Float) -> Float {
            let body = 0.0135*sin(4*a+ca)+0.0123*cos(7*a+1.52*t)
            let tip = 0.0072*sin(13*a-2.13*t)+0.0048*cos(21*a+3.8*t)
            return 1+body+tip
        }
        @inline(__always) func throb(_ a: Float) -> Float {
            1+0.026*cos(3*a+ca)+0.015*sin(9*a-1.08*t)
        }
        @inline(__always) func point(_ a: Float, _ f: Float, _ d: Float = 0, _ dz: Float = 0) -> XYZ {
            let r = lip(a)*f + throb(a)*inner*(1-f)
            let twist = a + f*6.18 + ca
            let wobble = 0.021*sin(twist*3+0.73*t)+0.0095*cos(twist*6+3.3*t)
            let pulse = r + d + 0.021*sin(twist*4+t)*(1-f)*f
            let hollow = 0.025 + 0.117*r*(1-0.6*r) + 0.04*sin(r*Float.pi)
            let h = (hollow + wobble*r + dz)*scale
            return XYZ(rx*pulse*cos(a), ry*(pulse*sin(a)+rise*(1-f)), h)
        }
        for j in 0..<rings {
            let f = Float(j) / Float(rings-1)
            let edge = inner + f*(1-inner)
            let phase = -spin - 1.6*(1-edge) + 0.074*sin(6*f+2.21*t)
            let v = mix1(f,edge,open*0.92)
            for i in 0...segments {
                let u = Float(i)/Float(segments)
                let a = tau*u + phase + 0.025*sin(3*tau*u+6.83*f+0.28*t)
                s.vertices[j*(segments+1)+i] = Vertex(point(a,f),u,v)
            }
        }
        // Broad, pointed brush strokes, not linked circular lines.
        for j in 0..<arms {
            let k = Float(j)
            let key = k*2.399963
            let radius = 0.14 + 0.74*(0.5+0.5*sin(key*2.74))
            let length = 0.34+1.24*(0.5+0.5*cos(1.165*k))
            let rate = 0.04+0.26*(1-radius)
            let pos = key-spin-rate*t
            let width = 0.013+0.015*(0.5+0.5*sin(4.12*k))
            let band: Float = [0.05,0.5,0.26,0.69,0.18,0.51,0.20][j%7]
            for i in 0..<steps {
                let f = Float(i)/Float(steps-1)
                let a = pos+f*length
                let v = radius + (0.5-f)*0.158*length + 0.011*cos(key+f*5.9+t)
                let w = width*max(0,sin(f*Float.pi))*(0.78+0.38*f+0.16*sin(a*7+ca))
                for l in 0..<lanes {
                    let u = Float(l)/Float(lanes-1)
                    let q = sat(v+(2*u-1)*w)
                    let p = point(a,q,0,0.0093+0.0013*cos(key+ca)+0.004*sin(u*Float.pi))
                    paint.vertices[(j*steps+i)*lanes+l] = Vertex(p,band+0.063*u,0.53)
                }
            }
        }
        for j in 0..<sparks {
            let k = Float(j)
            let wave = k*0.618034 + t*(0.12+0.056*sin(k*21.41))
            let f = wave-floor(wave)
            let loose = j%5 == 0
            let v = loose ? 1 : 0.025+0.961*sqrt(f)
            let a = k*6.723 - spin - f*2.1
            let w = loose ? 0.01+0.17*f*f : 0
            let p = point(a,v,w,0.021+(loose ? 0.18*f : 0.006*cos(k)))
            let freq = sat(0.48+0.58*cos(k*17.02))
            let len = scale*(0.0036+0.012*freq*freq)*sin(f*Float.pi)
            let dir = XYZ(sin(a),-cos(a),0)
            paint.bead(particles+6*j,p,len,dir,len*(1.18+0.55*cos(k*3.3)),0.61)
        }
        for i in 0...segments {
            let a = Float(i)*tau/Float(segments)
            for q in 0..<2 {
                let band: Float = q == 0 ? 0.108 : 0.046*open
                for j in 0..<7 {
                    let f=Float(j)/6
                    let p=point(a,q == 0 ? 1 : 0,band*(f*2-1),0.014)
                    glow.vertices[(q*(segments+1)+i)*7+j] = Vertex(p,f,0.45)
                }
            }
        }
    }
}
@inline(__always) private func mix1(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b-a)*t }

/// A bright lobed pulse coalesces above the hand, travels to the door and bursts
/// into a shower of beads. Separate widths for its core and luminous wake.
struct ThreadOfLight {
    let filaments = 4, steps = 40
    var s = Surface()
    var tip = Surface()
    init() {
        for _ in 0..<filaments { s.patch(steps,7,closed:false) }
        tip.patch(17,24)
        for _ in 0..<82 { tip.lozenge() }
    }
    mutating func sample(_ t: Float, from a: XYZ, to b: XYZ) {
        let axis = unit(b-a)
        let across = unit(simd_cross(axis,up),fallback:XYZ(1,0,0))
        let side = simd_cross(axis,across)
        let head = smooth(0,0.32,t)
        let tail = smooth(0.11,0.50,t)
        let lift: Float = min(0.051,simd_distance(a,b)*0.074)
        func path(_ x: Float) -> XYZ { a + (b-a)*x + up*(lift*sin(x*Float.pi)) }
        for j in 0..<filaments {
            let phi = tau*Float(j)/Float(filaments)
            for row in 0..<steps {
                let f = Float(row)/Float(steps-1)
                let x = tail+(head-tail)*f
                let a0 = 8.4*x-10.1*t+phi
                let width = max(0,sin(Float.pi*f))*(j == 0 ? 0.07 : 0.022)
                let spread: Float = j == 0 ? 0 : 0.011+0.014*x
                let p = path(x) + (cos(a0)*across + sin(a0)*side)*spread
                let d = -sin(a0)*across + cos(a0)*side
                for l in 0..<7 {
                    let uv = Float(l)/6
                    s.vertices[(j*steps+row)*7+l] = Vertex(p+d*((uv*2-1)*width),uv,0.4)
                }
            }
        }
        let r = (0.031+0.052*head)*smooth(0.0,0.078,t)*(1-smooth(0.33,0.5,t))
        for j in 0...16 {
            let q = (Float(j)/16-0.5)*Float.pi
            for i in 0..<24 {
                let u = Float(i)*tau/24
                let dir = (across*cos(u)+side*sin(u))*cos(q)+axis*(1.08*sin(q))
                let p = path(head)+dir*r*(1+0.042*sin(u*4+t*9))
                tip.vertices[j*24+i] = Vertex(p,0.71-0.35*cos(q)+0.17*sin(4*u+q*4+t*8),0.5)
            }
        }
        for i in 0..<82 {
            let k = Float(i)
            let f = smooth(0.28+0.054*sin(k),0.64+0.118*cos(4.941*k),t)
            let d = unit(across*sin(k*14.75)+side*cos(k*14.75)-axis*(0.7*sin(k*4)))
            let p = path(head)+d*((0.13+0.32*abs(cos(k*3)))*f)
            let len: Float = 0.009*(1+0.42*sin(k))*sin(f*Float.pi)
            tip.bead(17*24+6*i,p,len,d,2.3*len,0.5)
        }
    }
}
