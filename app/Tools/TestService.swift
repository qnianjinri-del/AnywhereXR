import Foundation
import simd

@main enum TestService {
    static func main() {
        var count=0
        func verify(_ ok:Bool,at line:Int=#line) {precondition(ok,"Service test \(line)");count+=1}
        for rate in [20,24,30,48,60,72,90,96,120] {
            let dt=1/Float(rate)
            for heading in stride(from:0,to:360,by:30) {
                let n=Float(heading)*Float.pi/180
                let x=XYZ(cos(n),0,sin(n))
                let origin=XYZ(-0.75,1.24,-1.21)
                for method in 0...8 {
                    var p=ServiceHands(),hit=false
                    for j in 1...rate*2 {
                        let t=Float(j)*dt
                        let u=smooth(0.48,1.28,t)
                        let a=method==6 ? -x:x
                        let delta:Float=method==2 ? 0:0.172*u
                        let gap:Float=t<0.31 && method != 4 ? 0.047:0.011
                        let l=origin-x*0.119-a*delta+(method==2 ? up*u:XYZ.zero)
                        let r=origin+x*0.119+a*(method==3 ? -delta:delta)+(method==2 ? up*u:XYZ.zero)
                        if method != 1 {p.sample(right:false,gap:gap,point:l,at:Double(t))}
                        let input:Float?=method==5 && (0.48..<0.76).contains(t) ? nil:gap
                        p.sample(right:true,gap:input,point:r,at:Double(t))
                        let state=p.evaluate(method==8 ? .off:.spread,at:Double(t),dt:dt,
                              horizontal:t<0.6 ? x:up,enabled:method != 7)
                        if method==0 && t>0.474 {verify(state.busy)}
                        if method != 0 || t<0.83 {verify(!state.open)}
                        if method==1 || method==4 || method==7 || method==8 {verify(!state.busy)}
                        hit = hit || state.open
                    }
                    verify(hit == (method==0))
                }
                for right in [true,false] {
                    var p=ServiceHands()
                    for j in 1...rate*2 {
                        let t=Float(j)*dt
                        let gap:Float = t<0.31 || t>1.62 ? 0.047:0.011
                        let pt=origin+x*((right ? 1:-1)*smooth(0.51,1.38,t)*0.212)
                        p.sample(right:right,gap:gap,point:pt,at:Double(t))
                        let r=p.evaluate(.stand,at:Double(t),dt:dt,horizontal:x,enabled:true)
                        verify(r.busy && !r.open)
                        verify(abs(p.angle)<=1.76)
                    }
                    verify(abs(p.angle-1.758*(right ? 1:-1))<0.02)
                    let locked=p.angle
                    p.release()
                    _=p.evaluate(.stand,at:2.61,dt:dt,horizontal:x,enabled:false)
                    verify(p.angle==locked)
                    let r=p.evaluate(.off,at:2.631,dt:dt,horizontal:x,enabled:true)
                    verify(p.angle==0 && !r.open && !r.busy)
                }
            }
        }
        print(count,"conditions verified across nine sample rates, twelve headings, both hands")
    }
}
