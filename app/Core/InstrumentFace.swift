import Foundation
import simd

/// Mesh pages share one vector-rasterized atlas. All glyphs and the
/// circuit marker use UV rectangles. No rasterization or string layout per frame.
struct InstrumentFace {
    var surface=Surface()
    var index=0
    let display:Bool
    init(wheel:Bool) {
        display=wheel
        let n=wheel ? 64:264
        _=surface.pad(n*4)
        for i in 0..<n {let base=i*4;surface.quad(base,base+1,base+2,base+3)}
    }
    mutating func clear(){index=0}
    mutating func end() {
        guard index<surface.count else {return}
        for i in index..<surface.count {surface.vertices[i] = .empty}
    }
    func point(_ x:Float,_ y:Float,_ front:Float)->XYZ {
        if display {return XYZ((x-640)*0.101/1280,(336-y)*0.0531/672,y<0 ? -0.00881 : 0.00026+front*0.0001)}
        // The lens labels occupy a narrow peripheral band. Keep the optical axis
        // open and allow the display to recede as the view moves off centre.
        let h=(x-640)*0.001238
        let v=atan((360-y)*0.001236)
        let r:Float=0.421-front*0.00032
        return XYZ(sin(h)*r*cos(v),sin(v)*r,-cos(h)*r*cos(v))
    }
    mutating func rect(_ x:Float,_ y:Float,_ w:Float,_ h:Float,_ cell:Int,level:Float=1,roll:Float=0) {
        guard index+4<=surface.count,w>0,h>0 else {return}
        var q=SIMD4<Float>(0,0,0,0)
        if cell>=64 && cell<80 {
            let i=cell-64,a=Float(i%8)*256,b=Float(i/8)*128+512
            q=SIMD4(a+5,b+5,a+251,b+123)
        } else {
            let a=Float(cell%16)*128,b=Float(cell/16)*128+(cell>=80 ? 128:0)
            let margin:Float=(48...63).contains(cell) ? 49:4
            q=SIMD4(a+margin,b+margin,a+128-margin,b+128-margin)
        }
        let co=cos(roll),si=sin(roll)
        for j in 0..<4 {
            let right=j==1 || j==2,top=j>1
            let u:Float=right ? w*0.5:-w*0.5
            let v:Float=top ? -h*0.5:h*0.5
            let p=point(x+u*co-v*si,y+v*co+u*si,level)
            surface.vertices[index+j]=Vertex(p,(right ? q.z:q.x)/2048,1-(top ? q.y:q.w)/1024)
        }
        index+=4
    }
    mutating func number(_ n:Int,_ x:Float,_ y:Float,_ w:Float,_ h:Float,_ count:Int,_ zeros:Bool=false) {
        var value=max(n,0)
        for i in 0..<count {
            if value<=0 && i>0 && !zeros {break}
            let glyph=value%10
            rect(x-Float(i)*w,y,w*1.34,h,glyph,level:3)
            value/=10
        }
    }
    mutating func clock(_ value:Float,_ x:Float,_ y:Float) {
        let raw=Int(max(0,min(599.99,value))*100)
        let mins=raw/6000, seconds=(raw/100)%60, hundredths=raw%100
        number(mins,x,y,14,23,1);rect(x+11,y,9,22,14)
        number(seconds,x+37,y,15,23,2,true);rect(x+48,y,9,23,11)
        number(hundredths,x+70,y,13,21,2,true)
    }
    mutating func wheel(_ s:PitRun) {
        clear()
        rect(640,401,362,405,s.gear>0 ? s.gear:10,level:4)
        number(s.drive.kph,273,277,84,117,3,true)
        number(Int(s.rpm),1209,276,57,121,5,true)
        for i in 0..<2 {
            let a=i==0 ? s.throttle:s.drive.brake
            let width=Float(260)*sat(a)
            let x:Float=i==0 ? 48:962
            rect(x+130,546,260,74,58)
            rect(x+width*0.5,546,width,74,i==0 ? 51:49,level:3)
        }
        // Two small acknowledgement strips rotate with the physical rim.
        for side in 0...1 {
            let held = (s.gripSides & (1 << side)) != 0
            rect(side==0 ? 18:1262,341,20,208,held ? 51:56,level:4)
        }
        let rpm=PitClock(s).redline
        for i in 0..<15 {
            let active=i<rpm
            let colour=(i<5 ? 51:(i<10 ? 49:52))
            rect(54.5+Float(i)*83.64,Float(-145),72,72,active ? colour+32:87,level:4)
        }
        end()
    }
    mutating func visor(_ s:PitRun,path:[SIMD2<Float>],origin:SIMD2<Float>) {
        clear()
        let drive=s.drive
        let opening=smooth(0.073,0.754,s.fireTime)
        let left=282-202*(1-opening),right=1280-left
        // Hairlines, the lock cue and active speed. No menu text across the road.
        for k:Float in [-1,1] {
            let x=k>0 ? right:left
            rect(x,424,224,187,96,level:0)
            rect(x,466,153,2.8,48)
            rect(x+k*88,452,34,3.3,48,roll:-k*0.878)
            rect(x+k*99,414,2.4,51,48)
            rect(x+k*99,373,2.8,14,53)
            rect(x-k*61,472,24,3.1,49)
            for j in 0..<5 {
                rect(x+k*110,398+Float(j)*11,j==2 ? 11:6,2,54)
            }
        }
        if s.fireTime<1.31 {
            let out=smooth(0,1.3,s.fireTime)
            rect(640,263,76,29,79)
            for d:Float in [-1,1] {rect(640+d*(69+out*182),263,55,2.5,48)}
        }
        number(drive.kph,left+29,414,29,53,3,true)
        rect(left+5,447,57,18,64)
        rect(left-61,409,19,38,48)
        rect(left-61,409,14.5,34,61,level:2)
        rect(left-61,409,21,25,s.gear>0 ? s.gear:10,level:3)
        // Individual shift segments follow real gearbox and rev cuts.
        for i in 0..<15 {
            let on=i<PitClock(s).redline
            let col=on ? (i<6 ? 51:(i<10 ? 49:52)):56
            rect(left-69+Float(i)*9.63,368,6.63,10,col,roll:0.173)
        }
        if drive.flap>0.035 {
            // Separate from the shift LEDs. The bar shows measured travel.
            rect(left+33,346,44,18,71)
            rect(left+61+8*drive.flap,346,16*drive.flap,6,51,level:3)
        }
        // Pit and out laps have no lap number. Show elapsed distance
        // in metres until the first timed crossing, then count timed laps.
        if drive.lap==0 {
            rect(right-42,447,45,17,drive.pit ? 67:69)
            number(Int(drive.odometer),right+25,447,11,17,4)
            rect(right+40,447,14,16,28,level:3)
        } else {
            rect(right-30,447,45,17,68)
            number(drive.lap,right+15,447,11,17,3)
        }
        for j in 0..<(path.count-1) {
            let a=path[j],b=path[j+1]
            let delta=b-a
            let centre=(a+b)/2
            rect(right+centre.x,398+centre.y,simd_length(delta)+1.35,2.43,j<3 ? 49:48,level:2,roll:atan2(delta.y,delta.x))
        }
        // A moving tick on the visor mirrors the measured rack angle.
        // No copy or extra floating controllers in the driver's sight line.
        if !s.auto && s.step == .ignition {
            rect(left,468,106,2.1,54)
            rect(left,468,2.1,7,48)
            rect(left-51*s.steer/1.45,468,6,9,s.gripSides==0 ? 48:51,level:4)
        }
        let mark=origin
        rect(right+mark.x,398+mark.y,13,13,82,level:4)
        rect(right+mark.x,398+mark.y,7.5,7.5,85,level:5)
        if drive.distance>3 {
            let segment=drive.splitAge<3.15
            if segment {
                rect(right-56,498,49,19,76)
            } else if drive.lap>0 {
                rect(right-61,498,18,19,34)
                number(drive.sector+1,right-46,498,13,19,1)
            }
            clock(segment ? drive.split:drive.lapTime,right-(drive.lap>0 ? 18:36),498)
            if drive.brake>0.135 {
                rect(left-35,496,58,21,73)
                let w=44*sat(drive.brake)
                rect(left+12+w/2,496,w,5,49)
            } else {
                rect(left-46,496,56,20,65)
                number(Int(s.rpm),left+54,496,13,21,5)
            }
        } else {
            let cue=PitClock(s)
            if s.fireTime>1.62 {
                for i in 0..<5 {rect(640+(Float(i)-2)*24,179,18,18,cue.roadGreen ? 83:(cue.enabled(i) ? 81:87))}
            }
        }
        end()
    }
}
