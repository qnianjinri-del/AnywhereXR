import Foundation
import simd

/// The motor display is explicitly illustrative. Coordinates and phases below
/// come from garage/drive.py and garage/topend.py. All distances are in metres.
/// A throw revolves in the XY plane about +Z. The six cylindrical slider axes
/// stay fixed in the two banks even while the assembly is rotated on the table.
enum PowerStroke {
    static let main=XYZ(0,0.254,0.877)
    static let axis=XYZ(0,0,1)
    static let radius:Float=0.02652
    static let length:Float=0.112
    static let turn=2*Float.pi
    static let origin=XYZ(0,0.671,1.14)
    static let magnify:Float=3.48
    struct Piston {
        let index:Int
        let s:Float
        let j:Int
        let normal:XYZ
        let tangent:XYZ
        let bearing:XYZ
        let phase:Float
        let fire:Float
        var id:String {(s<0 ? "L":"R")+String(j+1)}
        init(_ i:Int) {
            index=i
            s=i<3 ? -1:1;j=i%3
            let n:Float=sqrt(0.5)
            normal=XYZ(s*n,n,0)
            tangent=XYZ(s*n,-n,0)
            bearing=main+axis*(Float(j-1)*0.125+s*0.0115)
            phase=Float(j)*turn/3+s*Float.pi/12
            // One working stroke per bank pair, 120° apart through 720°.
            fire=(s<0 ? Float([60,300,540][j]):Float([660,180,420][j]))*(Float.pi/180)
        }
        func stroke(_ angle:Float)->Stroke {
            let a=angle+phase
            let pin=radius*XYZ(-sin(a),cos(a),0)
            let dx=simd_dot(pin,tangent)
            let lift=simd_dot(pin,normal)+sqrt(max(0,length*length-dx*dx))
            let p=pin+bearing,wrist=bearing+normal*lift
            var elapsed=(angle-fire).truncatingRemainder(dividingBy:2*turn)
            if elapsed<0 {elapsed+=2*turn}
            // Non-contact dwell near TDC, measured to the crown. Neither bank
            // is treated as a simple sinusoidal animation.
            let gap=max(0,0.1639-lift-0.0232-0.0012)
            func valve(_ center:Float)->Float {
                let x=min(1,abs(elapsed-center*Float.pi/180)/(114*Float.pi/180))
                return min(gap,0.0085*0.5*(1+cos(x*Float.pi)))
            }
            let pulse=smooth(0.02,0.21,elapsed)*(1-smooth(0.32,1.58,elapsed))
            return Stroke(pin:p,wrist:wrist,height:lift,exhaust:valve(258),admission:valve(463),spark:pulse)
        }
        func cam(_ angle:Float,port:Float)->Float {
            // The lobes on the authored mesh are rotated by 120° per cylinder.
            // Their local frame is reflected on the left bank.
            let peak=(port<0 ? Float(463):258)*(Float.pi/180)
            let zero=Piston(index<3 ? 0:3).fire
            return s*(Float.pi-port*0.964+0.5*(zero+peak-angle))
        }
        func valveAxis(_ side:Float)->XYZ {normal*cos(0.164)+tangent*(side*sin(0.164))}
    }
    struct Stroke {
        let pin:XYZ,wrist:XYZ
        let height:Float,exhaust:Float,admission:Float,spark:Float
        var center:XYZ {(pin+wrist)*0.5}
        var direction:XYZ {(wrist-pin)/length}
    }
    static let cylinders=(0..<6).map(Piston.init)
    static let datum=cylinders.map{$0.stroke(0)}
    enum Actuator {
        case crank,rod(Int),slider(Int),valve(Int,Float),cam(Int,Float),plug(Int)
        init?(_ name:String) {
            if name=="Crank" {self = .crank;return}
            for p in cylinders {
                let i=p.index
                if name=="Rod"+p.id {self = .rod(i);return}
                if name=="Piston"+p.id || name=="Pin"+p.id || name=="Rings"+p.id {self = .slider(i);return}
                let bank=p.s<0 ? "BankL":"BankR"
                if name==bank+"Spark"+String(p.j) {self = .plug(i);return}
                if name.hasPrefix(bank+"Valve"),let k=Int(name.suffix(2)),k/4==p.j {
                    self = .valve(i,k%4<2 ? -1:1);return
                }
                if p.j==0 {
                    if name==bank+"CamIn" {self = .cam(i,-1);return}
                    if name==bank+"CamOut" {self = .cam(i,1);return}
                }
            }
            return nil
        }
        func at(_ angle:Float,states:[Stroke],pivot:XYZ)->(XYZ,simd_quatf) {
            let z=axis,unitQ=simd_quatf(angle:0,axis:z)
            switch self {
            case .crank:return (main,simd_quatf(angle:angle,axis:z))
            case .slider(let i):return (states[i].wrist,unitQ)
            case .rod(let i):
                return (states[i].center,simd_quatf(from:datum[i].direction,to:states[i].direction))
            case .valve(let i,let side):
                let p=cylinders[i],state=states[i]
                return (pivot-p.valveAxis(side)*(side<0 ? state.admission:state.exhaust),unitQ)
            case .cam(let i,let side):
                return (pivot,simd_quatf(angle:cylinders[i].cam(angle,port:side),axis:z))
            case .plug:return (pivot,unitQ)
            }
        }
    }
}
