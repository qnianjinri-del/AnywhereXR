import Foundation
import simd

/// One row per compiled rigid part. Position and normal are Y-up. Texture origin
/// is bottom left. The two streams are adjacent in the archive, all little endian.
/// Material ranges count UInt32 indices. The RealityKit adapter uses byte offsets.
struct PitArchive: Sendable {
    struct Paint: Decodable, Sendable {
        let name: String, map: String
        let rough: Float, metal: Float, light: Float, opacity: Float, coat: Float
        let color: [Float]
    }
    struct RangeSpec: Decodable, Sendable {
        let paint: String
        let offset: Int, count: Int
    }
    struct Block: Decodable, Sendable {
        let key: String
        let basisAt:Int?
        let exposureAt:Int
        let at: Int, vertices: Int, elements: Int
        let slots: [RangeSpec]
        let low: [Float], high: [Float]
        var vEnd: Int { at + 32 * vertices }
        var limit: Int { vEnd + 4 * elements }
        var minimum: XYZ { XYZ(low[0],low[1],low[2]) }
        var maximum: XYZ { XYZ(high[0],high[1],high[2]) }
    }
    struct Spec: Decodable, Sendable {
        let version: Int, bytes: Int
        let palette: [Paint]
        let groups: [PartFlight]
        let surfaces: [Block]
    }
    let spec: Spec
    let data: Data
    let basis:Data
    let exposure:Data
    let root: URL
    init(_ directory: URL) throws {
        root=directory
        let d = try JSONDecoder().decode(Spec.self,from:Data(contentsOf:directory.appendingPathComponent("Pit.json")))
        let source=try Data(contentsOf:directory.appendingPathComponent("Pit.bin"),options:.mappedIfSafe)
        guard d.version == 2, d.bytes == source.count, d.bytes < 238_000_000,
            d.groups.count == d.surfaces.count, d.groups.count < 1024,
            Set(d.groups.map(\.name)).count == d.groups.count,
            Set(d.palette.map(\.name)).count == d.palette.count
        else { throw StageFault.art("RB19 · 清单") }
        let palette=Set(d.palette.map(\.name))
        for p in d.palette {
            guard p.color.count == 3,
                p.color.allSatisfy({ (0...1).contains($0) }),
                [p.rough,p.metal,p.opacity,p.coat].allSatisfy({ (0...1).contains($0) }),
                (0...8).contains(p.light),
                p.map.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber)})
            else {throw StageFault.art(p.name)}
        }
        let directions=try Data(contentsOf:directory.appendingPathComponent("Basis.bin"),options:.mappedIfSafe)
        let pores=try Data(contentsOf:directory.appendingPathComponent("Exposure.bin"),options:.mappedIfSafe)
        var last=0,basisEnd=0,shadeEnd=0
        for (g,v) in zip(d.groups,d.surfaces) {
            guard v.key == g.name, g.valid, !g.family.isEmpty, v.at==last, (1...2_000_000).contains(v.vertices),
                (1...6_000_000).contains(v.elements), v.limit<=d.bytes,
                v.low.count==3, v.high.count==3,
                (0..<3).allSatisfy({v.low[$0]<=v.high[$0] && v.low[$0] > -160 && v.high[$0]<160})
            else {throw StageFault.art(g.name)}
            guard v.exposureAt==shadeEnd,shadeEnd+v.vertices<=pores.count else {throw StageFault.art("01 · 天空遮蔽")}
            shadeEnd+=v.vertices
            if let start=v.basisAt {
                guard start==basisEnd,start+v.vertices*24<=directions.count else {throw StageFault.art("RB19 · 曲面基")}
                basisEnd=start+v.vertices*24
            }
            var stop=0
            for item in v.slots {
                guard item.offset==stop, item.count>0, item.count<=v.elements,
                      item.count%3==0,palette.contains(item.paint)
                else {throw StageFault.art(g.name+" / "+item.paint)}
                stop+=item.count
            }
            guard stop==v.elements else {throw StageFault.art(g.name+" · 颜色")}
            let valid=source.withUnsafeBytes { bytes in
                let stream=UnsafeRawBufferPointer(rebasing:bytes[v.vEnd..<v.limit]).bindMemory(to:UInt32.self)
                return stream.allSatisfy{ $0 < UInt32(v.vertices) }
            }
            guard valid else {throw StageFault.art(g.name+" · 索引")}
            last=v.limit
        }
        guard last==d.bytes && basisEnd==directions.count && shadeEnd==pores.count else {throw StageFault.art("RB19 · 尾部")}
        spec=d; data=source;basis=directions;exposure=pores
    }
}

/// Virtual movement is constrained to an access aisle around the race car. Physical
/// head motion is never forced or projected. Each cockpit entry is explicit.
struct PitAisle {
    static func room(_ v: XYZ, assembled: Bool) -> Float {
        func box(_ x:Float,_ z:Float,_ width:Float,_ depth:Float)->Float {
            let dx=abs(v.x-x)-width, dz=abs(v.z-z)-depth
            return hypot(max(dx,0),max(dz,0))+min(0,max(dx,dz))
        }
        let shell=min(4.405-abs(v.x),min(v.z+6.757,5.039-v.z))
        let car=assembled ? box(0,-0.148,1.055,2.91):box(0,-0.168,1.943,3.617)
        let rack=box(-3.753,1.911,0.57,1.44)
        let tool=min(box(-3.841,-0.399,0.67,0.52),box(3.788,-0.87,0.48,0.74),box(2.981,3.745,0.75,0.58))
        let gun=min(box(-3.551,-2.31,0.32,0.33),box(-3.042,2.447,0.32,0.33),
                    box(3.551,-2.051,0.32,0.33),box(3.551,2.707,0.32,0.33))
        return min(shell,car,rack,tool,gun)
    }
    static func permitted(at origin:XYZ, heading:XYZ, step:Float, run:PitRun) -> XYZ {
        guard step>0,step<=0.10,!run.isInsideCar,finite3(origin),finite3(heading) else {return .zero}
        let delta=step*unit(XYZ(heading.x,0,heading.z),fallback:.zero)
        let initial=room(origin,assembled:run.complete)
        let margin:Float=0.39
        for d in [delta,XYZ(delta.x,0,0),XYZ(0,0,delta.z)] where simd_length(d)>0.0001 {
            if room(origin+d,assembled:run.complete)>=min(margin,initial+0.00005){return d}
        }
        return .zero
    }
}

struct PitClock {
    var roadGreen=false
    var lightCount=0
    var redline=0
    var digits=[Int](repeating:0,count:5)
    init(_ s: PitRun) {
        let r=Int(max(0,min(s.rpm,15_000)).rounded())
        for j in 0..<5 {digits[j]=(r/[10000,1000,100,10,1][j])%10}
        if s.step == .ignition {
            roadGreen=s.green
            lightCount=min(5,max(0,1+Int(floor((s.fireTime-PitRun.firstLamp)/PitRun.lampStep))))
            let level=Float(r)/12400
            redline=min(15,max(0,Int((level*15).rounded())))
        } else if s.step == .complete && s.pitOpen {
            roadGreen=true
        } else if s.step == .helmet {
            let k=Int(s.visor*15)
            redline=max(0,min(15,k))
        }
    }
    func enabled(_ i:Int) -> Bool {
        i==5 ? roadGreen : (!roadGreen && i<lightCount)
    }
}
