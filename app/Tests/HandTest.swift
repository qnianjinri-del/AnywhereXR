import Foundation
import simd

/// Analytic test samples only. These exercise the same recognizer as ARKit.
extension Truth {
    static func hands() {
        var successes=0
        for hz in [30,45,60,75,90,96,120] {
            for angle in [-2.65,-0.15,0.0,1.91,3.02] {
                for dominant in [false,true] {
                    let yaw=simd_quatf(angle:Float(angle),axis:up)
                    var hands=GardenHands(), book=Restoration()
                    let step=1.0/Double(hz)
                    var cursor=0.0
                    @discardableResult func tick(_ ld:Float=0.05,_ rd:Float=0.05,
                                      span:Float=0.208,lift:Float=0,depth:Float=0,readYaw:Bool=false) -> Bool {
                        cursor+=step
                        let x=XYZ(-0.38,1.08,0.53)
                        let u=x+yaw.act(XYZ(-span*0.5,dominant ? 0 : lift,depth))
                        let v=x+yaw.act(XYZ(span*0.5,dominant ? lift : 0,depth))
                        hands.update(rightHand:false,gap:ld,at:cursor,point:u)
                        hands.update(rightHand:true,gap:rd,at:cursor,point:v)
                        let look = readYaw ? simd_quatf(angle:Float(cursor),axis:up) : yaw
                        var busy=true
                        switch hands.read(cursor,yaw:look,story:book,inspect:false) {
                        case .lift(let q):book.liftByHand(q)
                        case .spread(let q):book.sweep(q)
                        case .release:book.drop()
                        case .block:break
                        case .free:busy=false
                        case .inspect:preconditionFailure("Wrong stage")
                        }
                        book.advance(Float(step),reduced:false)
                        return busy
                    }
                    let p:Float=0.012,o:Float=0.052
                    // Never reconstruct before the first stone is attached.
                    tick()
                    for j in 0...hz { precondition(tick(p,p,span:0.2+Float(j)/Float(hz)*0.39)) }
                    for _ in 0...4 { tick() }
                    precondition(book.beat == .fallen && book.fraction==0 && book.lift==0)
                    // Each hand independently raises the first block. Partial holds stick.
                    for _ in 1...2 {
                        for j in 0...hz {
                            tick(dominant ? o:p,dominant ? p:o,lift:Float(j)/Float(hz)*0.089)
                        }
                        for _ in 0...hz { tick() }
                    }
                    precondition(book.beat == .latched && book.canSpread && !book.canLift)
                    // Common upward/depth motion and yaw are not a spread.
                    for j in 0...hz { precondition(tick(p,p,depth:Float(j)/Float(hz)*0.19,readYaw:j>0)) }
                    precondition(book.fraction<0.003)
                    // Loss of one hand, including stale timestamps, cancels the chord.
                    cursor+=0.37
                    precondition(tick(p,p,span:0.62))
                    for _ in 0...hz { tick(p,p,span:0.63) }
                    precondition(book.fraction<0.003)
                    for _ in 0...hz { tick() }
                    // A partial spread freezes until the user grips again.
                    for j in 0...2*hz {
                        let w=Float(j)/Float(2*hz)
                        precondition(tick(p,p,span:0.208+0.173*w,readYaw:j>0))
                    }
                    for _ in 0...hz { tick() }
                    let paused=book.fraction
                    precondition((0.40...0.53).contains(paused))
                    for _ in 0...hz { tick() }
                    precondition(book.fraction==paused && book.pigment==0)
                    // Complete the arc using another small reach; neither colour
                    // nor spray can precede the last stone.
                    for j in 0...2*hz {
                        tick(p,p,span:0.208+0.213*Float(j)/Float(2*hz))
                        precondition(book.fraction>=1 || book.pigment==0)
                    }
                    for _ in 0...3*hz { tick() }
                    precondition(book.finished && book.fraction==1 && book.lift==1)
                    successes+=1
                }
            }
        }
        var book=Restoration()
        book.alternate()
        for _ in 0...210 { book.advance(1/60,reduced:true) }
        precondition(book.beat == .latched)
        book.alternate()
        for _ in 0...120 { book.advance(1/60,reduced:false) }
        book.stopAuto()
        let f=book.fraction
        for _ in 0...120 { book.advance(1/60,reduced:false) }
        precondition(book.fraction==f && f>0.23 && f<0.54)
        book.alternate()
        for _ in 0...600 { book.advance(1/60,reduced:false) }
        precondition(book.finished)
        var removal=Study()
        removal.drag(XYZ(0.013,0.01,0.01))
        for _ in 0...90 { removal.update(1/60,reduced:false) }
        removal.end()
        precondition(removal.apart && removal.withdrawn==1)
        removal.drag(XYZ(-0.26,0.04,0));removal.end()
        precondition(removal.apart)
        removal.drag(XYZ(0,0,-0.125));removal.end()
        for _ in 0...99 { removal.update(1/60,reduced:false) }
        precondition(removal.withdrawn==0 && !removal.held)
        var single=Study()
        for j in 0...160 {
            single.drag(XYZ(-0.22,0,j<128 ? 0.08 : -0.07))
            single.update(1/90,reduced:false)
            if j==120 {precondition(single.apart && single.withdrawn==1)}
        }
        single.end()
        for _ in 0...180 { single.update(1/90,reduced:false) }
        precondition(single.withdrawn==0 && !single.apart)
        // Without ever releasing the right hand, add a second contact as
        // the sculpture latches. The same touch must not walk the viewer.
        for leftArrival in [45,58,109] {
            var h=GardenHands(),b=Restoration(),last:Float=0
            for j in 0...435 {
                let t=Double(j)/60
                let height=min(0.16,Float(max(j-9,0))*0.0048)
                let span=0.18+min(0.23,max(0,Float(j-126)*0.0027))
                h.update(rightHand:true,gap:j<7 ? 0.046:0.011,at:t,point:XYZ(span,1+height,0))
                h.update(rightHand:false,gap:j<leftArrival ? 0.046:0.011,at:t,point:XYZ(-span,1.1,0))
                if j==18 { precondition(h.preparing(t)) }
                switch h.read(t,yaw:simd_quatf(angle:0,axis:up),story:b,inspect:false) {
                case .lift(let u):b.liftByHand(u)
                case .spread(let u):b.sweep(u)
                case .release:b.drop()
                case .block,.free:break
                case .inspect: preconditionFailure()
                }
                b.advance(1/60,reduced:false)
                if j==124 { precondition(b.canSpread && b.fraction==0) }
                precondition(b.fraction>=last)
                last=b.fraction
            }
            precondition(b.finished)
        }
        var barrier=Restoration()
        barrier.liftByHand(1)
        for _ in 0...200 { barrier.advance(1/60,reduced:false) }
        barrier.sweep(0.64)
        for _ in 0...200 { barrier.advance(1/60,reduced:false) }
        barrier.sweep(0.08)
        precondition(barrier.target==0.64 && barrier.fraction==0.64)
        print("Hand-off before and after seating, single-grip return, one-way progress passed")
        print("Simulated thumb-index paths",successes,"opening order, lateral span, dropouts, regrip, colour gate, pause and inspection passed")
    }
}
