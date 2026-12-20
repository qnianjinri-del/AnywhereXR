import Foundation
import simd

struct Works: Decodable {
    struct Jet: Decodable {
        var id: Int
        var style: String
        var origin, v0: XYZ
        var radius, delay, duration: Float
        var end, normal: XYZ
        var pool: Bool
        /// Linear air drag, constant gravity, film wind field in metres, right-handed Y-up.
        @inline(__always) func flight(_ age: Float) -> (p: XYZ, v: XYZ) {
            // For k*t < .056 this series avoids cancellation at the smallest timesteps.
            let k: Float = 0.027
            let h = k * age
            let b = age*age*(0.5 - h*(1.0/6 - h*(1.0/24 - h*(1.0/120 - h/720))))
            let q = age - k*b
            let a = XYZ(0.816*k, -9.80665, -0.19584*k)
            return (origin + v0*q + a*b, v0*(1 - q*k) + a*q)
        }
    }
    struct Lip: Decodable {
        var origin, axis: XYZ
        var span, speed, duration, delay: Float
        var top: Bool
        var layer: Int
    }
    var jets: [Jet]
    var weirs: [Lip]
    static func read(_ dir: URL) throws -> Self {
        let w = try JSONDecoder().decode(Self.self, from: Data(contentsOf: dir.appendingPathComponent("Flow.json")))
        guard w.jets.count == 121, w.weirs.count == 752,
              w.jets.allSatisfy({ $0.duration > 0 && $0.duration < 2.1 && $0.radius > 0 && simd_distance($0.end, $0.flight($0.duration).p) < 0.001 }),
              w.weirs.allSatisfy({ $0.duration > 0 && $0.span > 0 }) else { throw StageFault.art("Flow.json") }
        return w
    }
}

private struct Arc {
    let j: Works.Jet
    let base, rings, sides, dropBase, spray, hits: Int
    let salt: Float
    let u, h, a, b: XYZ
    let finial: Bool
    let section: [SIMD2<Float>]
    init(_ nozzle: Works.Jet, _ mesh: inout Surface) {
        j = nozzle
        salt = Float(j.id) * 13.479
        finial = j.style == "finial"
        let far = j.style == "pipe"
        // Resolve the bend over the apex as well as advected ripples.
        rings = max(22, Int(j.duration*(far ? 48 : 55)))
        sides = finial ? 9 : 6
        base = mesh.patch(rings, sides)
        dropBase = mesh.count
        spray = far ? 19 : (finial ? 69 : 32)
        hits = far ? 7 : 14
        for _ in 0..<(spray+hits) { mesh.lozenge() }
        let seed = finial || j.style == "mask" ? XYZ(0,0,1) : up
        u = unit(simd_cross(j.v0, seed))
        h = unit(simd_cross(j.v0,u))
        a = unit(simd_cross(j.normal, abs(j.normal.z) < 0.8 ? XYZ(0,0,1) : up))
        b = unit(simd_cross(j.normal,a))
        var pairs: [SIMD2<Float>] = []
        for i in 0..<sides {
            let v = tau * Float(i) / Float(sides)
            pairs.append(SIMD2(cos(v),sin(v)))
        }
        section = pairs
    }
    func draw(_ mesh: inout Surface, _ t: Float, _ eye: XYZ) {
        let elapsed = max(0,t-j.delay)
        let front = min(elapsed,j.duration)
        let speed = simd_length(j.v0)
        let k = j.radius
        let fill = smooth(0,0.065,elapsed)
        let source = j.v0
        for row in 0..<rings {
            let age = min(Float(row) / Float(rings-1) * j.duration, front)
            let life = age/j.duration
            let emitted = t-age
            let state = j.flight(age)
            let w = unit(simd_cross(state.v, u))
            let hit = 1 - smooth(0.72,1,life)
            let ripple = hit*smooth(0,0.40,age)
            let pressure = (0.0088*sin(emitted*17+salt) + 0.0042*cos(emitted*31-salt*1.82))*hit
            let push = age * pressure
            let da = 0.57*cos(emitted*25+salt) + 0.17*sin(emitted*73-salt)
            let db = 0.47*sin(emitted*21.53-salt) + 0.17*cos(emitted*59+salt)
            let p = state.p + source*push + (u*da + h*db)*((k*0.49+age*0.029)*ripple)
            let spin = emitted * (52 + 0.7*Float(j.id%11)) + salt
            let grain = 0.23*cos(0.79*spin+salt) + 0.16*sin(1.88*spin)
            let breakup = smooth(finial ? 0.26 : 0.39, finial ? 0.72 : 1.27, age)
            // Fast, nearly vertical outlets lose coherence as the stream
            // slows at the apex. Move volume to separate spray instead of
            // letting the continuous tube swell into a solid wedge.
            let ratio = sqrt(speed / max(0.64, simd_length(state.v)))
            let surplus = max(0,ratio-1)
            let width = min(1,ratio) + surplus/(1+1.42*surplus)
            var r = k*width*fill
            r *= (1 + ripple * 0.18 + grain*smooth(0.01,0.28,age)) * (1 - breakup*0.64)
            if finial { r *= 1 - 0.68*smooth(0.22,0.59,age) }
            let e = unit(eye-p)
            let light = unit(e+XYZ(-0.84,0.51,0.28))
            let tUV = 0.5+0.47*sin(spin)
            for col in 0..<sides {
                let pair = section[col]
                let n = u*pair.x + w*pair.y
                let facet = 1 + ripple*0.11*sin(spin+Float(col)*4.53)
                let rim = 1-abs(simd_dot(n,e))
                let h = simd_dot(n,light)
                let glow = 0.205*rim*rim + 0.176*h + 0.24*smooth(0.70,0.98,h)
                let hue = sat(0.50 + glow + grain*0.45 + 0.165*breakup)
                mesh.vertices[base+row*sides+col] = Vertex(p+n*(r*facet), hue, tUV)
            }
        }
        for i in 0..<spray {
            let seed = salt + Float(i)*23.835
            let turn = t/j.duration + Float(i)*0.618034
            let life = turn-floor(turn)
            let age = life*j.duration
            let state = j.flight(age)
            let o = max(0,age - 0.16)
            let spread = min(1,life*2.15) * (k*1.43 + o*0.128)
            let p = state.p + (u*sin(seed)+h*cos(seed))*spread - up*(0.13*o*o)
            let rad = max(0.0036,min(0.017,k*0.35))*(1.05+0.41*sin(seed*2.461))
            let gate = smooth(0.08,0.27,age) * smooth(0,0.029,front-age) * smooth(1,0.855,life)
            mesh.bead(dropBase+6*i, p, rad*gate, unit(state.v), rad*gate*2.28, 0.6+0.31*sin(seed))
        }
        for i in 0..<hits {
            let seed = salt + Float(i)*2.39
            let turn = (t - j.delay - j.duration)*(2.84 + 0.66*sin(seed)) + Float(i)*0.618034
            let life = turn - floor(turn)
            let launch = 0.86 + 0.414*cos(seed*1.47)
            let age = life*(2*launch/9.80665)
            let radial = (a*cos(seed) + b*sin(seed))*(0.37 + 0.54*cos(seed*5.97))
            let velocity = radial + j.normal*launch
            let p = j.end + (velocity - up*(4.903325*age))*age
            let rad = (0.008 + 0.0036*cos(seed*3.3))*smooth(0,0.16,elapsed-j.duration)*smooth(1,0.69,life)
            mesh.bead(dropBase+6*(spray+i),p,rad,unit(velocity-up*(9.80665*age)),rad*1.7,0.92)
        }
    }
}

private struct Curtain {
    let lip: Works.Lip
    let base, rows: Int
    let across: XYZ
    let seed: Float
    init(_ w: Works.Lip, number: Int, _ mesh: inout Surface) {
        lip = w
        across = simd_cross(up, w.axis)
        rows = w.top ? 8 : 12
        base = mesh.patch(rows,3,closed:false)
        seed = Float(number)*1.348
    }
    func draw(_ mesh: inout Surface, _ t: Float) {
        let elapsed = max(0, t-lip.delay)
        let phaseSpeed = 8.3 + 2.33*sin(seed)
        let onset = smooth(0,0.04,elapsed)
        for row in 0..<rows {
            let age = min(elapsed, Float(row)*lip.duration/Float(rows-1))
            let s = age/lip.duration
            let phi = (t-age)*phaseSpeed + seed
            let f = 0.024*smooth(0,1,s*9)+lip.speed*age-0.011
            let pos = lip.origin + lip.axis*f - up*((0.175+4.903325*age)*age)
            let slide = 0.019*s*sin(phi+seed)
            let width = (0.93-0.476*s+0.106*sin(phi))*lip.span*onset
            for i in 0..<3 {
                let edge = Float(i-1)
                let ruffle = sin(3*phi+edge*7.4)
                let side = slide + edge*width*(1 + 0.19*ruffle)
                let depth = (0.002+0.007*s)*ruffle + 0.005*sin(phi+edge*13)
                let glint = 0.13*ruffle + 0.18*sin(11*edge - 1.31*phi)
                let hue = 0.58 + glint + 0.12*s
                mesh.vertices[base+row*3+i] = Vertex(pos+across*side+lip.axis*depth,hue,0.49+0.44*ruffle)
            }
        }
    }
}

/// One dynamic draw call for all outlets, sheets, spray, individual drops and impact foam.
struct Fountains {
    private let arcs: [Arc]
    private let falls: [Curtain]
    var s: Surface
    init(_ map: Works) {
        var mesh = Surface()
        arcs = map.jets.map { Arc($0, &mesh) }
        falls = map.weirs.enumerated().map { Curtain($1, number:$0, &mesh) }
        s = mesh
    }
    mutating func sample(_ t: Float, eye: XYZ) {
        for arc in arcs { arc.draw(&s,t,eye) }
        for fall in falls { fall.draw(&s,t) }
    }
}

struct Mirror {
    let base: [Vertex]
    var s: Surface
    init(_ mesh: Surface) { base = mesh.vertices; s = mesh }
    mutating func sample(_ t: Float, eye: XYZ) {
        for i in base.indices {
            var p = base[i].p
            let a = 5.35*p.x + 3.41*p.z - 3.6*t
            let b = 1.76*p.x - 7.83*p.z + 5.41*t
            let c = 16.2*p.x + 14.7*p.z + 6.4*t
            let ca = cos(a), cb = cos(b), cc = cos(c)
            let n = unit(XYZ(-0.027*ca-0.009*cb-0.021*cc,1,-0.017*ca+0.041*cb-0.019*cc))
            let ray = unit(simd_reflect(p-eye,n))
            let u = 0.5 + atan2(ray.x,-ray.z)/tau
            let region: Float = p.x < -10 ? 1 : (p.x > 10 ? 2 : 0)
            let v = min(0.994, max(0.006,acos(min(1,max(-1,ray.y)))/(Float.pi*0.58)))
            p.y += 0.005*sin(a)+0.0052*sin(b)+0.0013*sin(c)
            s.vertices[i] = Vertex(p,u,1-(region+v)/3)
        }
    }
}
