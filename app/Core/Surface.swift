import Foundation
import simd

/// On-disk WR3D and LowLevelMesh share one layout. Avoid SIMD3<Float>'s 16-byte stride here.
struct Vertex {
    var x: Float, y: Float, z: Float, u: Float, v: Float
    @inline(__always) init(_ p: XYZ, _ s: Float = 0.5, _ t: Float = 0.5) {
        x = p.x; y = p.y; z = p.z; u = s; v = t
    }
    var p: XYZ { XYZ(x, y, z) }
    static let empty = Vertex(.zero)
}

enum StageFault: LocalizedError {
    case art(String)
    var errorDescription: String? {
        switch self {
        case .art(let k): return "场景资源读取失败 · " + k
        }
    }
}

struct ArchiveMesh {
    var bytes: Data
    let nv: Int
    let ni: Int
    let low: XYZ
    let high: XYZ
    var boundary: Int { 40 + nv * MemoryLayout<Vertex>.stride }
    init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let fault = StageFault.art(url.lastPathComponent)
        guard MemoryLayout<Vertex>.stride == 20, data.count >= 40 else { throw fault }
        let header = data.withUnsafeBytes { raw -> [UInt32] in
            (0..<10).map { raw.loadUnaligned(fromByteOffset: $0*4, as: UInt32.self) }
        }
        guard header[0] == 0x44335257, header[1] == 1 else { throw fault }
        let n = Int(header[2]), m = Int(header[3])
        guard n > 2, m >= 3, m % 3 == 0, data.count == 40 + 20*n + 4*m else { throw fault }
        nv = n; ni = m
        low = XYZ(Float(bitPattern: header[4]), Float(bitPattern: header[5]), Float(bitPattern: header[6]))
        high = XYZ(Float(bitPattern: header[7]), Float(bitPattern: header[8]), Float(bitPattern: header[9]))
        guard finite3(low), finite3(high), simd_reduce_min(high-low) >= 0 else { throw fault }
        bytes = data
    }
    func unpack() -> Surface {
        var s = Surface()
        bytes.withUnsafeBytes { raw in
            s.vertices = (0..<nv).map { raw.loadUnaligned(fromByteOffset: 40 + 20*$0, as: Vertex.self) }
            s.indices = (0..<ni).map { raw.loadUnaligned(fromByteOffset: boundary + 4*$0, as: UInt32.self) }
        }
        return s
    }
}

struct Surface {
    var vertices: [Vertex] = []
    var indices: [UInt32] = []
    var count: Int { vertices.count }
    @discardableResult mutating func pad(_ n: Int) -> Int {
        let start = count
        vertices.append(contentsOf: repeatElement(Vertex.empty, count: n))
        return start
    }
    mutating func triangle(_ a: Int, _ b: Int, _ c: Int) {
        indices.append(UInt32(a)); indices.append(UInt32(b)); indices.append(UInt32(c))
    }
    mutating func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        triangle(a,b,c); triangle(c,d,a)
    }
    /// Successive rings along an arc, with optionally closed circumference.
    @discardableResult mutating func patch(_ rings: Int, _ sides: Int, closed: Bool = true) -> Int {
        let start = pad(rings*sides)
        for i in 0..<(rings-1) {
            let row = start + i*sides
            for j in 0..<(closed ? sides : sides-1) {
                let k = (j+1)%sides
                quad(row+j, row+k, row+sides+k, row+sides+j)
            }
        }
        return start
    }
    @discardableResult mutating func lozenge() -> Int {
        let q = pad(6)
        for i in 0..<4 {
            let a = q+i, b = q+(i+1)%4
            triangle(a,b,q+4); triangle(b,a,q+5)
        }
        return q
    }
    @inline(__always) mutating func bead(_ q: Int, _ p: XYZ, _ r: Float, _ axis: XYZ, _ l: Float, _ tint: Float) {
        let a = unit(simd_cross(axis, XYZ(0.307, 0.72, -0.51)), fallback: up)*r
        let b = simd_cross(axis, a)
        vertices[q] = Vertex(p+a, 0.91, tint); vertices[q+1] = Vertex(p+b, 0.80, tint)
        vertices[q+2] = Vertex(p-a, 0.49, tint); vertices[q+3] = Vertex(p-b, 0.61, tint)
        vertices[q+4] = Vertex(p+axis*l, 0.97, tint); vertices[q+5] = Vertex(p-axis*l, 0.70, tint)
    }
    func valid() -> Bool {
        count > 0 && indices.count % 3 == 0 && indices.allSatisfy { $0 < UInt32(count) } &&
        vertices.allSatisfy { finite3($0.p) && $0.u.isFinite && $0.v.isFinite }
    }
}
