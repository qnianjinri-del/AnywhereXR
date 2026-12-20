import Foundation
import RealityKit
import Metal

@MainActor final class Orchestra {
    private struct Carrier {
        let prop: Prop
        let rest: ArchiveMesh
        let ids: [UInt16]
        let layer: StoneMetal.Page?
        let backupNormals: [SIMD4<Int8>]
    }
    private let book: Reassembly
    private let gpu: StoneMetal?
    private var rows=[simd_float4x4]()
    private var pages=[Carrier]()
    private var previous: Float = -1
    private var priorEye = XYZ.zero
    init(_ folder:URL) throws {
        book=try Reassembly(folder)
        gpu=try? StoneMetal()
        book.write(&rows,fraction:0,viewer:nil)
    }
    func animated(_ name: String) -> Bool { book.binding[name] != nil }
    func register(_ prop: Prop,_ key: String) throws {
        guard let ids=book.binding[key] else { return }
        let mesh=try ArchiveMesh(url:Art.file(key+".wtr"))
        guard ids.count==mesh.nv else { throw StageFault.art(key) }
        let layer=try? gpu?.page(mesh,ids)
        let p=Carrier(prop:prop,rest:mesh,ids:ids,layer:layer,backupNormals:layer==nil ? try mesh.facing():[])
        pages.append(p)
        deform(p)
    }
    func validate() throws {
        guard pages.count==book.pages.count else { throw StageFault.art("Return.wrg") }
        #if DEBUG && targetEnvironment(simulator)
        let k=pages.allSatisfy{$0.layer != nil} ? "Metal":"CPU"
        try? "\(k) \(book.parts.count) parts \(pages.count) buffers".write(
            to:URL.cachesDirectory.appendingPathComponent("Return-Compute.txt"),atomically:true,encoding:.utf8)
        #endif
    }
    /// Used for loading before a scene has a renderer, and as a fallback for a
    /// device without a usable compute pipeline. It reads the unmodified source.
    private func deform(_ p: Carrier) {
        p.prop.storage.withUnsafeMutableBytes(bufferIndex:0) { dst in
            p.rest.bytes.withUnsafeBytes { original in
                let src=original.baseAddress!.advanced(by:40).assumingMemoryBound(to:Vertex.self)
                let out=dst.baseAddress!.assumingMemoryBound(to:FlyingVertex.self)
                let normals=p.layer?.normals.contents().assumingMemoryBound(to:SIMD4<Int8>.self)
                for j in 0..<p.rest.nv {
                    let v=src[j]
                    let matrix=rows[Int(p.ids[j])]
                    let t=matrix*SIMD4(v.p,1)
                    let q=XYZ(t.x,t.y,t.z)
                    let shade=FlyingVertex.weight(v.p,q,normals?[j] ?? p.backupNormals[j],matrix)
                    out[j]=FlyingVertex(Vertex(q,v.u,v.v),fill:shade)
                }
            }
        }
    }
    func perform(_ fraction: Float, eye: XYZ?, warming:Bool=false) {
        let viewer=eye ?? .zero
        if !warming && previous==fraction && (fraction<=0 || fraction>=1 || simd_distance(priorEye,viewer)<0.052) { return }
        priorEye=viewer; previous=fraction
        book.write(&rows,fraction:fraction,viewer:eye)
        guard let gpu, pages.allSatisfy({$0.layer != nil}), let command=gpu.queue.makeCommandBuffer(),
              let buffer=gpu.palette(rows) else {
            for p in pages { deform(p) }
            return
        }
        let out=pages.map { $0.prop.storage.replace(bufferIndex:0,using:command) }
        if let pass=command.makeComputeCommandEncoder() {
            pass.label="Returning stones"
            for (page,dst) in zip(pages,out) {
                gpu.transform(page.layer!,to:dst,poses:buffer,encoder:pass)
            }
            pass.endEncoding()
            command.commit()
        } else {
            command.commit()
            for p in pages { deform(p) }
        }
    }
}
