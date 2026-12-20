import Foundation
import simd

/// Dynamic optical layers in the same metre-space as the craft. Billboard cores
/// and edge-on ribbons follow the eye direction while the source remains fixed.
struct ArcLight {
    private(set) var sheet=Surface()
    private(set) var used=0
    private var last=0
    private var eye=XYZ.zero
    private let X=XYZ(1,0,0), Z=XYZ(0,0,1)
    private let centre=XYZ(21,14,-93)
    private let twist=simd_quatf(angle:0.47,axis:XYZ(0,0,1))*simd_quatf(angle:-0.99,axis:XYZ(1,0,0))
    init() {
        for _ in 0..<1420 {
            let n=sheet.pad(4)
            sheet.quad(n,n+1,n+2,n+3)
        }
    }
    private mutating func stamp(_ tile:Int,_ a:XYZ,_ b:XYZ,_ c:XYZ,_ d:XYZ) {
        let i=used*4
        guard i+3<sheet.count else{return}
        let col=Float(tile%4),row=Float(2-(tile/4))
        let u0=(col+0.002)*0.25,u1=(col+0.998)*0.25,v0=(row+0.002)/3,v1=(row+0.998)/3
        sheet.vertices[i]=Vertex(a,u0,v0)
        sheet.vertices[i+1]=Vertex(b,u1,v0)
        sheet.vertices[i+2]=Vertex(c,u1,v1)
        sheet.vertices[i+3]=Vertex(d,u0,v1)
        used+=1
    }
    private mutating func glow(_ tile:Int,_ center:XYZ,_ radius:Float,_ vertical:Float=1,angle:Float=0) {
        guard radius>0.0002 else{return}
        let normal=unit(eye-center)
        let x=unit(simd_cross(up,normal),fallback:X)
        let y=simd_cross(normal,x)
        let u=(x*cos(angle)+y*sin(angle))*radius
        let v=(y*cos(angle)-x*sin(angle))*(radius*vertical)
        stamp(tile,center-u-v,center+u-v,center+u+v,center-u+v)
    }
    private mutating func streak(_ tile:Int,_ p:XYZ,_ q:XYZ,_ a:Float,_ b:Float) {
        let v=unit(simd_cross(q-p,eye-p),fallback:up)
        stamp(tile,p-v*a,q-v*b,q+v*b,p+v*a)
    }
    private func at(_ a:Float,_ radius:Float,_ z:Float)->XYZ {
        centre+twist.act(XYZ(cos(a)*radius,sin(a)*radius,z))
    }
    // Twin photonic uplinks leave the nacelles, roll over the wings, and
    // converge at the far-side bridge. Curves have depth in both eyes.
    private let antennaAngle:Float=1.864
    private func relayPath(_ u:Float,_ start:XYZ,_ end:XYZ,_ side:Float)->XYZ {
        let v=1-u
        let p=XYZ(side*5.86,3.93,-18.53)
        let q=XYZ(side*22.9,19.63,-47.76)
        let a=start*(v*v*v)+p*(3*v*v*u)
        let b=q*(3*u*u*v)+end*(u*u*u)
        return a+b
    }
    private mutating func traverse(_ age:Float,_ wing:XYZ,_ dest:XYZ,_ side:Float) {
        guard age<2.88 else{return}
        let t=pow(smooth(0,1.67,age),1.46)
        let wake=pow(smooth(1.13,2.677,age),1.47)
        let fade=smooth(-0.536,0.048,age)*(1-smooth(1.79,2.68,age))
        let flicker:Float=1+0.09*cos(10.3*age)
        let launch=fade*(1-smooth(0.49,1.41,age))*flicker
        glow(2,wing,0.582*launch)
        glow(0,wing,0.23*launch)
        if age<=0 || t<=wake {return}
        let top=relayPath(t,wing,dest,side)
        let corona=(0.41+0.045*simd_distance(eye,top))*fade
        glow(2,top,corona)
        glow(10,top,corona*0.526)
        if side>0 {
            let impact=smooth(1.37,1.749,age)*(1-smooth(1.84,2.59,age))
            glow(2,dest,14.2*impact)
            glow(11,dest,20.15*impact,0.105)
        }
        let steps=91
        var p=relayPath(wake,wing,dest,side)
        var lastA=p,lastB=p
        for j in 1...steps {
            let w=Float(j)/Float(steps)
            let u=wake+(t-wake)*w
            let q=relayPath(u,wing,dest,side)
            let axis=unit(q-p)
            let tangent=unit(simd_cross(up,axis),fallback:X)
            let normal=simd_cross(tangent,axis)
            let spin=Float.pi*side*(u*8.0-age*1.716)
            let radius:Float=0.051+0.0064*simd_distance(eye,q)
            let amp=sin(Float.pi*w)*radius*1.767
            let v=tangent*(cos(spin)*amp)+normal*(sin(spin)*amp)
            let tail=max(0.052,1-smooth(0.94,1,u))
            let taper=smooth(-0.15+0.15*smooth(0.0,0.034,wake),0.17,w)
            let width=fade*radius*(0.83+0.35*w)*tail*taper
            let a=q+v,b=q-v
            streak(4,p,q,width*1.67,width*1.67)
            streak(7,lastA,a,width*0.56,width*0.56)
            streak(6,lastB,b,width*0.454,width*0.454)
            if j%13==0 {glow(0,a,width*1.9)}
            p=q;lastA=a;lastB=b
        }
    }
    private mutating func power(_ age:Float,_ steady:Bool) {
        let first=smooth(1.49,4.56,age)
        if first<0.0001 {return}
        let settle=smooth(4.04,7.68,age)
        let count=144
        let base=antennaAngle
        let turning:Float=steady ? 0:0.119*age
        for side:Float in [-1,1] {
            var p=at(base,37.79,4.772)
            let arc=side*Float.pi*first
            for j in 0..<count {
                let k=Float(j)/Float(count)
                let angle=base+arc*(k+1/Float(count))
                let q=at(angle,37.79,4.772)
                let spacing:Float = j%12 == 11 ? 0:1
                let strength=0.89+0.12*sin(k*tau*3-turning*3)
                let h=(0.917-0.714*settle)*spacing*strength
                if h>0 {
                    streak(4,p,q,h,h)
                }
                p=q
            }
            let hit=smooth(1.28,1.634,age)*(1-smooth(4.131,5.68,age))
            glow(2,p,3.38*hit)
        }
        let bow=smooth(2.01,4.444,age)
        if bow>0.0001 {
            for i in 0..<21 {
                let f=Float(i)/21*tau-turning
                let p=at(f,43.07,-8.01)
                let q=at(f+0.05*bow,43.07,-8.01)
                streak(5,p,q,0.112,0.331)
                glow(3,q,0.888)
            }
        }
        if age>4.1 && age<7.5 {
            let burst=smooth(4.11,4.61,age)*(1-smooth(4.641,7.29,age))
            let p=centre+twist.act(Z*25.54)
            glow(2,p,8.7*burst)
            glow(11,p,17.99*burst,0.073)
        }
    }
    private mutating func lights(_ time:Float,roll:Float) {
        for i in 0..<9 {
            let a=Float(i)*tau/9+0.115+roll
            let p=at(a,47.65,0.092)
            let t=max(0,cos(time*2.77-Float(i)*1.33))
            glow(3,p,0.384+0.74*(t*t*t*t*t))
        }
        for i in 0..<12 {
            let a=Float(i)*tau/12
            let p=at(a,3.54,27.02)
            let f:Float=max(0,cos(2.73*time-Float(i)*0.53))
            glow(3,p,0.19+f*f*f*f*0.54)
        }
        for i in 0..<36 {
            let a=Float(i)*tau/36+roll
            let p=at(a,37.87,4.85)
            glow(0,p,0.718)
        }
        // The two beacon pairs act as a fixed reference during egress.
        for s:Float in [-1,1] {
            for z:Float in [-5.71,-8.83] {
                let p=XYZ(s*(abs(z)*0.205+2.586),-0.29,z)
                glow(2,p,0.262)
            }
        }
    }
    // Glass, not a head-locked layer. Optical marks sit 0.6 mm above the two
    // machined panels and stay on their sight lines if the user leans sideways.
    private mutating func displays(_ f:ArcFlight,_ time:Float) {
        if eye.z < 0.27 {return}
        let pixel:Float=0.632/1536
        for side:Float in [-1,1] {
            let a=simd_quatf(angle:-side*0.58,axis:up)*simd_quatf(angle:-0.327,axis:X)
            let origin=XYZ(1.056*side,-0.359,0.375)
            let right=a.act(X)*pixel
            let above=a.act(up)*pixel
            let base=origin+a.act(Z*0.01562)-right*768+above*432
            func panel(_ x:Float,_ y:Float)->XYZ {base+right*x-above*y}
            let center=panel(438,465)
            let progress=side<0 ? f.window : (f.captured ? f.unfold:sat((f.sun+0.54)*0.885))
            let head=side<0 ? 4:6
            let value=tau*(0.026+0.932*progress)
            var first=center+above*306
            for j in 1...62 {
                let k=Float(j)/62
                let t=value*k
                let last=center+(right*sin(t)+above*cos(t))*306
                let size:Float=j%5==0 ? 0.0031:0.0069
                streak(head,first,last,size,size)
                first=last
            }
            let dot=right*47,top=above*47
            stamp(side<0 ? 0:10,first-dot-top,first+dot-top,first+dot+top,first-dot+top)
            for j in 0..<9 {
                let u=(Float(j)+0.5)/9
                if progress>=u {
                    let x=908+61*Float(j)
                    streak(j<7 ? head:5,panel(x,741),panel(x+46,741),0.0053,0.0053)
                }
            }
            if side<0 {
                for k in 0..<12 {
                    let angle=Float(k)*tau/12+0.632*f.window
                    let r:Float=96+187*f.window
                    let p=center+(right*cos(angle)-above*sin(angle))*r
                    let u=right*26,v=above*26
                    stamp(k%3==0 ? 1:0,p-u-v,p+u-v,p+u+v,p-u+v)
                }
                let x=908+542*(0.5+0.5*sin(time*1.047-0.3))
                streak(6,panel(x,588),panel(x,689),0.0034,0.0034)
            } else {
                for j in 0..<4 {
                    let angle=0.37+Float(j)*0.86
                    let t=time*(0.23+Float(j)*0.065)+Float(j)*1.31
                    let x=sin(t)*301,y=cos(t)*(j%2==1 ? 129:102)
                    let p=center+right*(x*cos(angle)-y*sin(angle))-above*(x*sin(angle)+y*cos(angle))
                    let u=right*44,v=above*44
                    stamp(j%2==0 ? 0:1,p-u-v,p+u-v,p+u+v,p-u+v)
                }
            }
        }
    }
    private mutating func shackle(_ f:ArcFlight,_ center:XYZ,_ scale:Float) {
        guard f.aiming,scale>0.01 else{return}
        let track=XYZ(f.armX,f.armY,0)
        let length=simd_length(track)
        let a:Float=0.345
        let passed=sat(f.dwell/a)
        if f.centered {
            var p=center+up*(0.308*scale)
            for i in 1...32 {
                let u=tau*passed*Float(i)/32
                let q=center+XYZ(sin(u),cos(u),0)*(0.308*scale)
                if passed>0.02 {streak(6,p,q,0.017,0.017)}
                p=q
            }
            glow(10,center,0.115*scale*passed)
        }else if length>0.001 {
            let dir=track/length
            let p=center+dir*(scale*min(0.581,0.188+length*0.401))
            let flank=simd_cross(Z,dir)*0.039
            for j in 0..<3 {
                let q=p-dir*(Float(j)*0.06*scale)
                let tip=q-dir*0.043
                streak(5,q+flank,tip,0.019,0.021)
                streak(5,q-flank,tip,0.019,0.021)
            }
        }
    }
    private mutating func driveRing(_ f:ArcFlight,_ time:Float) {
        let axis=simd_quatf(angle:-0.618,axis:X)
        let center=XYZ(0,-0.317,0.766)-up*(1.65*smooth(0,1,f.lever))
        let origin=center+axis.act(Z*0.127)
        let r:Float=0.089+0.012*sin(time*1.752)
        glow(f.handEngaged ? 10:0,origin,r)
        if f.window>0.008 || f.handEngaged {
            let local=center+axis.act(Z*0.087)
            let x=axis.act(X),y=axis.act(up)
            let progress=tau*max(0.01,f.window)
            var p=local+y*0.193
            for j in 1...96 {
                let a=progress*Float(j)/96
                let q=local+(x*sin(a)+y*cos(a))*0.193
                if j%8 != 0 {streak(f.window>0.956 ? 6:4,p,q,0.0043,0.0043)}
                p=q
            }
            glow(2,p,0.021)
        }
    }
    private mutating func orrery(_ f:ArcFlight,_ time:Float) {
        let m=f.moon
        let scale=m.growth
        if scale<0.008 {return}
        let pos=f.eye+m.center
        let h:Float=0.00166*scale
        for layer in 0..<2 {
            let lean:Float=layer==0 ? -0.328:0.628
            let tilt:Float=layer==0 ? 0.283:-0.194
            let axis=simd_quatf(angle:lean,axis:Z)*simd_quatf(angle:tilt,axis:X)
            let a=axis.act(X)*scale,b=axis.act(Z)*scale
            let r:Float=layer==0 ? 0.121:0.103
            func point(_ t:Float,_ radius:Float)->XYZ {
                pos+(a*cos(t)+b*sin(t))*radius
            }
            let phase:Float=layer==0 ? 2.93-time*0.704 : -0.71+time*0.859
            let tile=layer==0 ? 4:5
            let count=116
            var p=point(0,r)
            for j in 1...count {
                let t=Float(j)*tau/Float(count)
                let q=point(t,r)
                if layer==0 || (j%3 != 0) {streak(tile,p,q,h,h)}
                if layer==0 && j%4==0 {
                    let u=point(t,r+((j%12==0) ? 0.0062 : 0.0024))
                    streak(6,q,u,h,h*0.827)
                }
                p=q
            }
            let moonlet=point(phase,r)
            glow(layer==0 ? 2:3,moonlet,scale*0.0154)
            glow(layer==0 ? 0:1,moonlet,scale*0.0074)
            p=moonlet
            for i in 1...18 {
                let t=phase+(layer==0 ? 1:-1)*Float(i)*0.023
                let q=point(t,r)
                let w=0.003*scale*(1-Float(i)/19)
                streak(tile,p,q,w,w*0.935);p=q
            }
        }
        if !m.manual {
            let emitter=pos-up*0.119
            glow(0,emitter,0.037*scale,0.25)
            for i in 0...2 {
                let a:Float=Float(i)*2.0944+time*Float.pi*0.14
                let u=X*cos(a)+Z*sin(a)
                let q=pos+u*0.024*scale-up*(0.071*scale)
                streak(7,emitter+u*0.008*scale,q,0.0017*scale,0.0001)
            }
        }
        let marker=pos+m.attitude.act(unit(XYZ(-0.139,-0.682,0.719))*(m.radius*1.013))
        if m.rotating {glow(3,marker,scale*0.0095)}
    }
    mutating func frame(_ f:ArcFlight,observer:XYZ,reduced:Bool) {
        eye=observer;used=0
        let time=reduced ? 0:f.seconds
        if f.window>0.12 {
            lights(time,roll:f.roll)
            let e=f.signalAge
            if e > -0.66 && !reduced {
                for s:Float in [-1,1] {
                    let wing=ArcFlight.datum+XYZ(s*2.79755,0.48361,-0.3312)
                    let p=at(antennaAngle,37.79,4.772)
                    traverse(e-(s>0 ? 0.085:0),wing,p,s)
                }
                power(e,false)
            } else if reduced && f.locked {power(9.3,true)}
        }
        if f.eye.z < -1.8 {
            let (p,q)=f.shipPose(reduced:reduced)
            for s:Float in [-1,1] {
                let node=p+q.act(XYZ(s*0.739,-0.096,0.336))
                glow(0,node,0.127+0.138*(1-f.dock))
            }
            if f.stop == .lock && !f.moving && !f.onPath {
                let engaged=f.centered && (f.aiming || f.engaged)
                let zoom=smooth(0.948,1.0,f.cruise)*(1-smooth(0.478,0.836,f.dock))
                let c=ArcFlight.datum+XYZ(0,0.055,0.988)
                if !f.retracting && zoom>0.009 {
                    glow(engaged ? 9:8,c,(engaged ? 0.301:0.359)*zoom,angle:engaged ? 0:0.08*sin(time*1.4))
                    shackle(f,c,zoom)
                }
                let catchGlow=smooth(0.635,0.955,f.dock)*(1-smooth(0.08,0.938,f.unfold))
                for j in 0..<3 {
                    let t=Float(j)*tau/3 + Float.pi/2
                    glow(10,ArcFlight.datum+XYZ(0.445*cos(t),-0.441,-0.445*sin(t)),catchGlow*0.277)
                }
            }
        }
        if f.moon.visible {orrery(f,time)}
        displays(f,time)
        if f.stop == .bridge && f.lever<0.997 {driveRing(f,time)}
        if last>used {
            for k in used*4..<last*4 {sheet.vertices[k] = .empty}
        }
        last=used
    }
}
