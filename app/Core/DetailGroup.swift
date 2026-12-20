import Foundation
import simd

/// Measured in the coordinate space of the same authored Pit.bin meshes.
/// No per-frame recentering. The bounding sphere encloses both endpoints of
/// every translation and every corner, including intermediate release stops.
enum DetailGroup:String,CaseIterable,Identifiable,Sendable {
    case piston="活塞与连杆",hot="涡轮热端",motor="动能电机",clutch="多片离合器",
         gear="八挡齿轮组",valves="配气机构",crank="曲轴与轴承",cold="压气机",
         brake="前轮刹车",diff="差速器"
    var id:String {rawValue}
    func neighbour(_ delta:Int)->Self {
        let all=Self.allCases
        let i=all.firstIndex(of:self) ?? 0
        return all[(i+delta%all.count+all.count)%all.count]
    }
    var base:simd_quatf {
        let pose:(Float,Float,Float)
        switch self {
        case .piston:pose=(0.055,0.62,-0.785398)
        case .valves:pose=(0.21,-1.126,-0.785398)
        case .crank:pose=(0.28,-1.28,-0.32)
        case .gear:pose=(0.235,-1.041,-0.42)
        case .clutch:pose=(0.221,-1.12,0)
        case .motor:pose=(0.204,-1.127,0)
        case .brake:pose=(0.195,0.83,-0.12)
        case .diff:pose=(0.187,0.52,-0.09)
        case .hot:pose=(0.181,-0.741,-0.105)
        case .cold:pose=(0.161,2.237,0.067)
        }
        return simd_quatf(angle:pose.0,axis:XYZ(1,0,0))*simd_quatf(angle:pose.1,axis:up)*simd_quatf(angle:pose.2,axis:XYZ(0,0,1))
    }
    struct Track {
        let key:String
        let by:XYZ
        let begin:Float
        let end:Float
        func offset(_ a:Float)->XYZ {
            let s=smooth(begin,end,sat(a))
            if key.hasPrefix("BankLValve") {
                let k=Int(key.suffix(2)) ?? 0
                let side:Float=k%4<2 ? 1:-1
                // Centre the pneumatic cartridge in the milled opening,
                // then fan the two rows out only after clearing the head.
                let x = -0.00252*smooth(0.042,0.132,s)+0.02452*smooth(0.632,1,s)
                return XYZ(-0.70710678,0.70710678,0)*(-0.146*s)+XYZ(0.70710678,0.70710678,0)*(x*side)
            }
            return by*s
        }
    }
    var flights:[Track] {
        let x=XYZ(1,0,0),y=up,z=XYZ(0,0,1)
        let n=XYZ(-0.70710678,0.70710678,0),t=XYZ(0.70710678,0.70710678,0)
        var out=[Track]()
        func move(_ k:String,_ d:XYZ,_ a:Float=0,_ b:Float=1) {
            out.append(.init(key:k,by:d,begin:a,end:b))
        }
        switch self {
        case .piston:
            move("PinL1",z*0.122,0.197,0.649)
            move("RingsL1",n*0.076,0,0.638)
            move("PistonL1",n*0.024,0.601,1)
            move("RodL1",-n*0.048,0.601,1)
        case .hot:
            move("RotorHot",z*0.071)
            move("Turbine",-z*0.051)
        case .cold:
            move("RotorCold",-z*0.067)
            move("Compressor",z*0.046)
        case .motor:
            move("KineticEndL",-z*0.341,0,0.884)
            move("KineticEndR",z*0.346,0,0.882)
            move("KineticSleeve",-z*0.264,0.098,1)
            move("KineticWinding",.zero)
            move("KineticRotor",z*0.295,0.138,1)
        case .clutch:
            move("ClutchDrum",-z*0.118,0.03,0.73)
            for i in 0..<10 {
                let j=Float(i)
                move("Friction0\(i)",z*(0.008+j*0.016),(9-j)*0.032,1-0.023*j)
            }
        case .gear:
            move("Primary",-y*0.091-z*0.291)
            move("Layshaft",y*0.091-z*0.291)
            for i in 1...8 {
                let dz=z*(0.287+(Float(i)-4.5)*0.022)
                move("PrimaryGear\(i)",dz-y*0.091)
                move("LayshaftGear\(i)",dz+y*0.091)
            }
        case .valves:
            move("BankLCover",n*0.284,0,0.765)
            move("BankLCaps",n*0.186,0.065,0.88)
            for i in 0..<3 {move("BankLSpark\(i)",n*0.143,0.337,0.952)}
            move("BankLCamIn",n*0.118+t*0.094,0.164,0.875)
            move("BankLCamOut",n*0.118-t*0.094,0.164,0.875)
            move("BankLHead",-n*0.006,0.15,0.97)
            for i in 0..<12 {
                move(String(format:"BankLValve%02d",i),-n*0.146+t*(i%4<2 ? 0.022:-0.022),0.318+Float(i/4)*0.037,1)
            }
        case .crank:
            move("Crank",y*0.042)
            for i in 0..<4 {move("MainCap\(i)",-y*0.062,0.08*Float(i),1)}
        case .brake:
            move("FLUpright",x*0.184,0.183,1)
            move("FLDisc",-x*0.079,0.313,1)
            move("FLClamp",z*0.119,0,0.612)
            move("FLLock",-x*0.171,0,0.75)
        case .diff:
            move("CrownL",-x*0.171,0,0.814)
            move("CrownR",x*0.171,0,0.814)
            move("Spider",.zero)
        }
        return out
    }
}

struct DetailRig {
    struct Box {
        let low:XYZ
        let high:XYZ
        var corners:[XYZ] {
            (0..<8).map {u in
                let x=u & 1==0 ? low.x:high.x
                let y=u & 2==0 ? low.y:high.y
                let z=u & 4==0 ? low.z:high.z
                return XYZ(x,y,z)
            }
        }
    }
    static let radius:Float=0.582
    static let facing=PitView.engine.bearing.inverse
    static let centre=PitView.engine.eye+facing.act(XYZ(0,-0.044,-1.241))
    let focus:XYZ
    let scale:Float
    let layout:[DetailGroup.Track]
    let group:DetailGroup
    init?(_ group:DetailGroup,boxes:[String:Box]) {
        var ends=[XYZ]()
        layout=group.flights
        for part in layout {
            guard let b=boxes[part.key] else {return nil}
            for c in b.corners {ends.append(c);ends.append(c+part.by)}
        }
        guard let p=ends.first else {return nil}
        let lo=ends.reduce(p) {simd_min($0,$1)}
        let hi=ends.reduce(p) {simd_max($0,$1)}
        let centre=(lo+hi)*0.5
        let radius=ends.map {simd_length($0-centre)}.max() ?? 0
        guard radius>0.021 && radius<0.88 else {return nil}
        focus=centre
        scale=Self.radius/radius
        self.group=group
    }
    func turn(_ yaw:Float,_ tilt:Float)->simd_quatf {
        let q=simd_quatf(angle:yaw,axis:up)
        let b=simd_quatf(angle:tilt,axis:XYZ(1,0,0))
        return simd_normalize(Self.facing*b*q*group.base)
    }
}
