import Foundation
import Metal
import simd

/// Only moving geometry has this auxiliary UV set. Its first lane represents
/// diffuse skylight recovered when a hidden joint is exposed. UV0, the light
/// atlas, is never repacked or replaced during travel.
struct FlyingVertex {
    var vertex: Vertex
    var sky: Float16
    var padding: Float16 = 0.5
    @inline(__always) init(_ v: Vertex, fill: Float = 0) {
        vertex = v; sky = Float16(fill)
    }
    @inline(__always) static func weight(_ p:XYZ,_ q:XYZ,_ n:SIMD4<Int8>,_ transform:simd_float4x4) -> Float {
        let source = SIMD4<Float>(Float(n.x),Float(n.y),Float(n.z),0) / 127
        let w = transform * source
        let sun: Float = max(0,w.x*0.776+w.y*0.461+w.z*0.491)
        let sky = 0.160 + max(0,w.y)*0.168 + 0.423*sun
        return sky * smooth(0.06,0.90,simd_distance(p,q))
    }
}

extension ArchiveMesh {
    /// Area-weighted bind normals, with boundaries at the UV cuts. Compute once
    /// on load, then rotate with the same rigid palette that drives the sculpture.
    func facing() throws -> [SIMD4<Int8>] {
        var values = [XYZ](repeating:.zero,count:nv)
        try bytes.withUnsafeBytes { (s: UnsafeRawBufferPointer) throws in
            let v = s.baseAddress!.advanced(by:40).assumingMemoryBound(to:Vertex.self)
            let f = s.baseAddress!.advanced(by:boundary).assumingMemoryBound(to:UInt32.self)
            for i in stride(from:0,to:ni,by:3) {
                let a=Int(f[i]),b=Int(f[i+1]),c=Int(f[i+2])
                guard a<nv,b<nv,c<nv else { throw StageFault.art("Normals") }
                let face=simd_cross(v[b].p-v[a].p,v[c].p-v[a].p)
                values[a]+=face; values[b]+=face; values[c]+=face
            }
        }
        return values.map { v in
            let n = simd_clamp(v/sqrt(max(1e-24,simd_length_squared(v))),XYZ(repeating:-1),XYZ(repeating:1))*127
            return SIMD4<Int8>(Int8(n.x.rounded()),Int8(n.y.rounded()),Int8(n.z.rounded()),0)
        }
    }
}

/// Command encoding shared by the visionOS renderer and the offline GPU parity test.
/// A single compute pass updates the 11 vertex streams, once when the hands move.
/// An immutable bind pose avoids accumulated error and permits arbitrary scrubbing.
final class StoneMetal {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let pipeline: any MTLComputePipelineState
    private let lanes: Int
    private static let program = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { packed_float3 p; packed_float2 uv; };
    struct FlyingVertex { packed_float3 p; packed_float2 uv; half2 light; };
    kernel void transport(device const Vertex *rest [[buffer(0)]],
                          device const ushort *map [[buffer(1)]],
                          device const float4x4 *poses [[buffer(2)]],
                          device FlyingVertex *next [[buffer(3)]],
                          device const char4 *normals [[buffer(4)]],
                          uint i [[thread_position_in_grid]]) {
        float3 p = float3(rest[i].p);
        float4x4 m = poses[map[i]];
        float3 q = (m * float4(p,1)).xyz;
        float3 n = (m * (float4(normals[i]) * (1.f/127.f))).xyz;
        float sun = max(0.f,dot(n,float3(.776f,.461f,.491f)));
        float fill = .160f + max(0.f,n.y)*.168f + .423f*sun;
        next[i].light = half2(half(fill*smoothstep(.06f,.90f,distance(p,q))),half(0.5f));
        next[i].p = packed_float3(q);
        next[i].uv = rest[i].uv;
    }
    """
    struct Page {
        let count: Int
        let original: any MTLBuffer
        let indices: any MTLBuffer
        let normals: any MTLBuffer
    }
    init() throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let q=gpu.makeCommandQueue() else {
            throw StageFault.art("Metal")
        }
        let library = try gpu.makeLibrary(source:Self.program,options:nil)
        guard let f=library.makeFunction(name:"transport") else { throw StageFault.art("transport") }
        let state = try gpu.makeComputePipelineState(function:f)
        device=gpu; queue=q; pipeline=state
        lanes=min(256,min(state.maxTotalThreadsPerThreadgroup,state.threadExecutionWidth*4))
    }
    func page(_ mesh: ArchiveMesh, _ bindings: [UInt16]) throws -> Page {
        let bad=StageFault.art("WRM2")
        guard MemoryLayout<FlyingVertex>.stride == 24 else { throw bad }
        guard mesh.nv == bindings.count else { throw bad }
        let rest = mesh.bytes.withUnsafeBytes { p in
            device.makeBuffer(bytes:p.baseAddress!+40,length:mesh.boundary-40,options:.storageModeShared)
        }
        let ids = bindings.withUnsafeBytes { p in
            device.makeBuffer(bytes:p.baseAddress!,length:p.count,options:.storageModeShared)
        }
        let facing = try mesh.facing().withUnsafeBytes { p in
            device.makeBuffer(bytes:p.baseAddress!,length:p.count,options:.storageModeShared)
        }
        guard let rest, let ids,let facing else { throw bad }
        return Page(count:bindings.count,original:rest,indices:ids,normals:facing)
    }
    func palette(_ table: [simd_float4x4]) -> (any MTLBuffer)? {
        table.withUnsafeBytes { p in
            device.makeBuffer(bytes:p.baseAddress!,length:p.count,options:.storageModeShared)
        }
    }
    func transform(_ layer: Page, to output: any MTLBuffer, poses: any MTLBuffer,
                   encoder: any MTLComputeCommandEncoder) {
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(layer.original,offset:0,index:0)
        encoder.setBuffer(layer.indices,offset:0,index:1)
        encoder.setBuffer(poses,offset:0,index:2)
        encoder.setBuffer(output,offset:0,index:3)
        encoder.setBuffer(layer.normals,offset:0,index:4)
        encoder.dispatchThreads(MTLSize(width:layer.count,height:1,depth:1),
                                threadsPerThreadgroup:MTLSize(width:lanes,height:1,depth:1))
    }
}
