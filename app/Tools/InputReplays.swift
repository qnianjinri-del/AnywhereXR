import Foundation
import simd
@main enum InputReplays {
    static func poses() {
        var samples = 0
        for side:Float in [-1,1] {
            for size: Float in [0.72, 0.89, 1.0, 1.22, 1.38] {
                for n in 0 ..< 33 {
                    let frame = simd_quatf(angle: .pi * Float(n) / 16,
                        axis: simd_normalize(SIMD3<Float>(0.7, Float(n % 4)-2, 0.45)))
                    let wrist = SIMD3<Float>(0.42*side,1.03,-0.73)
                    func finger(_ digit:Int, _ curl:Float) -> DigitChain {
                        let f = Float(digit)
                        let reach:Float = [0.079,0.088,0.081,0.064][digit]
                        let p = SIMD3<Float>((1.5-f)*0.020*side,0.087-f*0.003,0)
                        let a = p + SIMD3<Float>(0,cos(curl*1.16),sin(curl*1.16))*(reach*0.47)
                        let b = a + SIMD3<Float>(0,cos(curl*2.82),sin(curl*2.82))*(reach*0.29)
                        let c = b + SIMD3<Float>(0,cos(curl*3.91),sin(curl*3.91))*(reach*0.24)
                        func pos(_ p:SIMD3<Float>)->SIMD3<Float> {wrist + frame.act(p*size)}
                        return DigitChain(pos(p),pos(a),pos(b),pos(c))
                    }
                    func pose(_ i:Float,_ m:Float,_ r:Float,_ p:Float)->PalmShape {
                        PalmShape(wrist:wrist,index:finger(0,i),middle:finger(1,m),
                            ring:finger(2,r),little:finger(3,p))!
                    }
                    let open=pose(0.16,0.20,0.16,0.24)
                    let fist=pose(0.80,1,0.87,0.91)
                    let loose=pose(0.67,0.76,0.76,0.54)
                    let point=pose(0.04,1,1,1)
                    let pinch=pose(0.88,0.16,0.28,0.35)
                    precondition(open.openness > 0.76 && open.grip < 0.20)
                    precondition(fist.grip > 0.82 && fist.openness < 0.20)
                    precondition(loose.grip > 0.60)
                    precondition(point.grip < 0.20 && pinch.grip < 0.30)
                    samples += 5
                }
            }
        }
        print("anatomical samples",samples)
    }

    static func contacts() {
        var cases = 0
        for hz in [24,30,60,90,120] {
            for interval: Double in [0.15,0.24,0.45,0.63,0.82] {
                for near: Float in [0.012,0.020,0.0245,0.026] {
                    var rec=PinchPair()
                    var hits = 0
                    for i in 0 ... Int(1.56*Double(hz)) {
                        let t = Double(i)/Double(hz)
                        let k = t-0.117
                        let squeeze = (0...0.068).contains(k) || (interval...(interval+0.068)).contains(k)
                        let skip = k>0.07 && k<0.099
                        let gap:Float? = skip ? nil : (squeeze ? near:0.035)
                        if rec.update(gap:gap,at:t) { hits += 1 }
                    }
                    precondition(hits == 1, "miss \(hz)Hz \(near)m \(interval)s")
                    cases += 1
                }
            }
            for kind in 0...5 {
                var rec = PinchPair()
                for i in 0 ... hz*4 {
                    let t = Double(i) / Double(hz)
                    var d:Float? = 0.046
                    switch kind {
                    case 0: if t > 0.1 { d = 0.012 }
                    case 1: if t > 0.1 { d = i%2 == 0 ? 0.012 : 0.029 }
                    case 2: d = (i % hz < hz/2) ? 0.012 : 0.045
                    case 3: d = (i % hz < hz/2) ? nil : 0.011
                    case 4: d = t < 0.1 ? 0.040:0.028
                    default: d = i%2 == 0 ? 0.0322 : 0.0251
                    }
                    precondition(!rec.update(gap:d,at:t), "false pinch \(kind)")
                }
                cases += 1
            }
        }
        print("double pinch traces",cases)
    }

    static func steering() {
        func grip(_ side: Float, arc: Float, twist: Float,
                  shift: SIMD2<Float> = .zero) -> WheelHand {
            let center = SIMD2<Float>(-1.43, 1.172) + shift
            let radius:Float = 0.145
            let spoke = SIMD2<Float>(cos(arc),-sin(arc)) * (radius*side)
            let row = SIMD2<Float>(sin(twist),cos(twist)) * 0.054
            let palm = SIMD2<Float>(cos(twist),-sin(twist)) * 0.060
            return WheelHand(center + spoke,row,palm)
        }
        var scenarios = 0
        for hz in [24, 30, 60, 90, 100, 120] {
            for mode in [1,2,3] {
                for command:Float in [-1.29, -0.85, -0.24, -0.10, 0, 0.10, 0.24, 0.85, 1.29] {
                    for wristOnly in [false,true] where !wristOnly || mode != 3 {
                        var wheel=DirectWheel()
                        for i in 0 ... hz {
                            let t = Double(i) / Double(hz)
                            let a = command * min(1,Float(t*2))
                            let shift:SIMD2<Float> = mode == 3 ? [Float(t)*0.11,Float(t)*0.063] : .zero
                            let l = grip(-1,arc:wristOnly ? 0:a,twist:a,shift:shift)
                            let r = grip( 1,arc:wristOnly ? 0:a,twist:a,shift:shift)
                            let angle = wheel.update(left: mode == 2 ? nil:l,right:mode == 1 ? nil:r,at:t)
                            precondition(angle.isFinite && angle*command >= -0.0001)
                        }
                        precondition(abs(wheel.radians - command) < 0.045, "angle \(wheel.radians), wanted \(command)")
                        let old = wheel.radians
                        let b = grip(-1,arc:0,twist:0)
                        wheel.update(left:b,right:nil,at:1.01)
                        if mode != 1 { precondition(abs(wheel.radians-old)<0.001) }
                        for i in 1 ... hz {
                            wheel.update(left:nil,right:nil,at:1.01+Double(i)/Double(hz))
                        }
                        precondition(wheel.hands == 0 && abs(wheel.radians)<0.002)
                        scenarios += 1
                    }
                }
            }
        }
        for sign: Float in [-1,1] {
            for side: Float in [-1,1] {
                for motion in 0..<3 {
                    var wheel=DirectWheel()
                    var before:Float=0
                    for frame in 0 ... 140 {
                        let amount = Float(frame) / 140
                        var hand = grip(side,arc:0,twist:motion == 0 ? 0 : sign * amount * 1.23)
                        hand.position.y -= sign * side * amount * (motion == 2 ? 0.062 : 0.15)
                        let value = wheel.update(left:side<0 ? hand:nil, right:side>0 ? hand:nil,at:Double(frame)/90)
                        precondition(value*sign >= before-0.001, "turn unexpectedly reversed")
                        before = value*sign
                    }
                    precondition(before > 0.75)
                    scenarios += 1
                }
            }
        }
        print("steering paths",scenarios)
    }

    static func swipe() {
        var cases = 0
        for hz in [24, 30, 60, 90, 120] {
            for time:Double in [0.12,0.25,0.62,1.05] {
                for height:Float in [0.89,1.02,1.32,1.68] {
                    var stroke = VisorStroke()
                    let n = Int(ceil(Double(hz)*time))
                    for i in 0 ... n {
                        let a = Float(i)/Float(n)
                        stroke.sample([0.18 + a*0.023,height-0.129*a,-0.43-0.024*a],relaxed:true,at:Double(i)/Double(hz))
                    }
                    precondition(stroke.locked && stroke.fraction==1)
                    cases += 1
                }
            }
            for kind in 0...5 {
                var stroke = VisorStroke()
                for i in 0 ... (hz*3) {
                    let t = Double(i)/Double(hz)
                    var p = SIMD3<Float>(0.1,1.3,-0.6)
                    switch kind {
                    case 0: p.y += Float(t)*0.19
                    case 1: p.x += Float(t)*0.44; p.y -= Float(t)*0.09
                    case 2: p.y += 0.009 * sin(Float(t)*77)
                    case 3: p.y -= Float(t)*0.22
                    case 4: if t>0.5 {p.y -= 0.26}
                    default: p.y -= Float(t)*0.03
                    }
                    stroke.sample(p, relaxed: kind != 3, at:t)
                    precondition(!stroke.locked, "false swipe case \(kind)")
                }
                cases += 1
            }
        }
        print("visor drops and negative controls",cases)
    }

    static func holds() {
        var trials=0
        for hz in [24,30,60,90,120] {
            for strength:Float in [0.62,0.78,0.97] {
                var latch=GraspLatch()
                for i in 0 ... hz {
                    let now = Double(i)/Double(hz)
                    latch.update(now > 0.52 && now < 0.579 ? nil : strength,at:now)
                    if now > 0.085 {precondition(latch.held(at:now))}
                }
                precondition(!latch.held(at:1.125))
                latch.update(strength,at:1.20)
                precondition(!latch.held(at:1.20))
                latch.update(strength,at:1.26)
                precondition(latch.held(at:1.26))
                latch.update(0.11,at:1.268)
                precondition(!latch.held(at:1.268))
                trials += 1
            }
        }
        print("grip, occlusion, release",trials)
    }

    static func main() { poses(); contacts(); steering(); swipe(); holds() }
}
