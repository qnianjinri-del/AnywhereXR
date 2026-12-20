import Foundation
import simd

/// Each half-frame was sampled in the basis of the final, installed mesh. Pose
/// centres use metres. Blocks returning from outside the panorama are introduced
/// over a few samples so there is no one-frame pop behind a visitor.
struct AirPose {
    var p: XYZ
    var r: simd_quatf
    init(_ p: XYZ, _ r: simd_quatf = simd_quatf(angle:0,axis:up)) {
        self.p = p; self.r = r
    }
    func toward(_ other: Self, _ t: Float) -> Self {
        if t <= 0 { return self }
        if t >= 1 { return other }
        let q = simd_slerp(r,other.r,t)
        return Self(p+(other.p-p)*t,q)
    }
    func applied(around centre: XYZ, scale: Float = 1) -> simd_float4x4 {
        let a = simd_float3x3(r)
        let t = p - (a*centre)*scale
        return simd_float4x4(SIMD4(a.columns.0*scale,0), SIMD4(a.columns.1*scale,0),
                             SIMD4(a.columns.2*scale,0), SIMD4(t,1))
    }
}

struct StoneRoute {
    let samples: [AirPose]
    let home: XYZ
    private struct Export: Decodable {
        var first: Int, subdivision: Int, framesPerSecond: Int
        var home: [Float]
        var samples: [[Float]]
    }
    init(_ folder: URL) throws {
        let invalid = StageFault.art("WestPath.json")
        let path = folder.appendingPathComponent("WestPath.json")
        let data = try JSONDecoder().decode(Export.self,from:Data(contentsOf:path))
        guard data.first == 99, data.subdivision == 4, data.framesPerSecond == 24,
              data.home.count == 3, data.samples.count == 181 else { throw invalid }
        home = XYZ(data.home[0],data.home[1],data.home[2])
        samples = try data.samples.map { a in
            guard a.count == 7, a.allSatisfy({ $0.isFinite }) else { throw invalid }
            let q = simd_quatf(ix:a[3],iy:a[4],iz:a[5],r:a[6])
            guard abs(q.length-1)<0.00001 else { throw invalid }
            return AirPose(XYZ(a[0],a[1],a[2]),q.normalized)
        }
        guard simd_distance(home,samples.last!.p)<0.0001 else { throw invalid }
    }
    func at(_ frame: Float) -> AirPose {
        let k = min(180,max(0,(frame-99)*4))
        let i = min(179,Int(k))
        return samples[i].toward(samples[i+1],k-Float(i))
    }
    func raised(_ t: Float) -> AirPose {
        // Skip the film's static lead and settle exactly into the surveyed socket.
        if t<=0 { return at(100) }
        if t>=1 { return AirPose(home) }
        return at(104 + 40*t)
    }
}

/// Single palette for the whole building. Index zero is fixed masonry.
/// One page per light atlas. A chart seam can duplicate a vertex, never its motion.
struct Reassembly {
    struct Section: Decodable {
        let name: String
        let count: Int, offset: Int, triangles: Int
    }
    struct Directory: Decodable {
        let frame: Int, subdivision: Int, frames: Int, bones: Int
        let poses: Int, centres: Int, bytes: Int
        let pages: [Section]
    }
    struct Part {
        var home: XYZ
        var radius: Float
        var show: Float
        var start: Float
        var end: Float
    }
    let parts: [Part]
    let pages: [Section]
    let binding: [String:[UInt16]]
    private let poses: [AirPose]
    let frameCount: Int
    init(_ folder: URL) throws {
        let bad = StageFault.art("Return.wrg")
        let file = try Data(contentsOf:folder.appendingPathComponent("Return.wrg"),options:.mappedIfSafe)
        guard file.count > 16 else { throw bad }
        let h = file.withUnsafeBytes { b in
            (0..<4).map { Int(b.loadUnaligned(fromByteOffset:$0*4,as:UInt32.self)) }
        }
        let b = 16 + h[1]
        guard h[0] == 0x324d5257, h[3] == 1, h[1] <= 262144, b+h[2] == file.count,
              b%4==0 else { throw bad }
        let table = try JSONDecoder().decode(Directory.self,from:file.subdata(in:16..<b))
        let n = table.bones, frames = table.frames
        guard table.bytes==h[2], n>0, n<65535, frames==225, table.frame==142, table.subdivision==2,
              table.poses == 0, table.centres==28*n*frames, table.centres+28*n<=table.bytes,
              Set(table.pages.map(\.name)).count==table.pages.count else { throw bad }
        frameCount = frames; pages = table.pages
        var slots = [String:[UInt16]](), rows = [AirPose](), info = [Part]()
        rows.reserveCapacity(n*frames)
        try file.withUnsafeBytes { raw in
            func scalar(_ i: Int) -> Float { raw.loadUnaligned(fromByteOffset:b+4*i,as:Float.self) }
            func xyz(_ k:Int) -> XYZ { XYZ(scalar(k),scalar(k+1),scalar(k+2)) }
            for i in 0..<(n*frames) {
                let k = 7*i
                let p = xyz(k)
                let rot = simd_quatf(vector:SIMD4(xyz(k+3),scalar(k+6)))
                guard finite3(p), simd_length(p)<150, abs(rot.length-1)<0.00001 else { throw bad }
                rows.append(AirPose(p,rot))
            }
            for i in 0..<n {
                let k = table.centres/4+7*i
                let d = Part(home:xyz(k),radius:scalar(k+3),show:scalar(k+4),start:scalar(k+5),end:scalar(k+6))
                guard d.radius>0, d.radius<100, d.show>=100, d.show<=254, d.start<=d.end,
                      simd_distance(d.home,rows[(frames-1)*n+i].p)<0.0001 else { throw bad }
                info.append(d)
            }
            var used = [Bool](repeating:false,count:n+1)
            for layer in table.pages {
                guard layer.count>2, layer.count<3_000_000, layer.offset>=table.centres+28*n,
                      layer.offset%2==0, layer.offset <= table.bytes-2*layer.count else { throw bad }
                let values = UnsafeBufferPointer(start:raw.baseAddress!.advanced(by:b+layer.offset)
                    .assumingMemoryBound(to:UInt16.self),count:layer.count)
                for j in values {
                    guard Int(j)<=n else { throw bad }
                    used[Int(j)]=true
                }
                slots[layer.name] = Array(values)
            }
            guard used.dropFirst().allSatisfy({$0}) else { throw bad }
        }
        parts=info; poses=rows; binding=slots
    }

    /// Centre of each rigid assembly from exactly two adjacent half-frames.
    /// Nearby moving assemblies curve away from the eyes. Pieces below the
    /// viewer stay low rather than cutting across the centre of the field of view.
    /// Start, end, standing ruins and the separately manipulated stone are unchanged.
    func write(_ out: inout [simd_float4x4], fraction: Float, viewer: XYZ?) {
        if out.count != parts.count+1 { out = Array(repeating:matrix_identity_float4x4,count:parts.count+1) }
        let t = sat(fraction), x = t*Float(frameCount-1)
        let k = min(frameCount-2, Int(x)), f = x-Float(k)
        let frame = 142+0.5*x
        let a = k*parts.count, b = a+parts.count
        for i in parts.indices {
            let part=parts[i]
            if t>=1 || frame>part.end+6 {
                out[i+1] = matrix_identity_float4x4
                continue
            }
            let apparent = smooth(part.show-0.7,part.show+3.4,frame)
            if apparent < 0.00001 {
                // A zero-area primitive costs no fragments and has no collision shape.
                out[i+1] = simd_float4x4(diagonal:SIMD4(0,0,0,1))
                continue
            }
            var pose = poses[a+i].toward(poses[b+i],f)
            if let viewer, frame>part.start-1.5 && frame<part.end+1.5 {
                let delta = pose.p-viewer
                let safe = 1.03+min(part.radius,3.15)*apparent
                let d = simd_length(delta)
                if d < safe+1.1 && t>0 {
                    let ease = smooth(part.start-1.5,part.start+4,frame)*(1-smooth(part.end-4,part.end+1.5,frame))
                    let h = safe-d
                    let bend = 0.5*(h + sqrt(h*h+0.213)) * (1-smooth(safe+0.05,safe+1.1,d))
                    let axis = delta / max(0.16,d)
                    pose.p += axis * (ease*bend*smooth(0,0.037,t))
                }
            }
            out[i+1] = pose.applied(around:part.home,scale:apparent)
        }
    }
}
