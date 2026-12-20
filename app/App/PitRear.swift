import Foundation
import MetalKit
import RealityKit
import simd

/// A pair of low-resolution view-dependent mirror feeds. The triangles in
/// Rear.bin are compiled from the same road. Only normals, invisible forward
/// parts and overlays are stripped from this second-pass representation.
@MainActor final class PitRear {
    private struct Manifest:Decodable {
        struct Item:Decodable {
            let first:Int,count:Int,car:Bool,center:[Float],reach:Float
        }
        let vertices:Int,indices:Int,parts:[Item]
    }
    private struct Cluster {
        let first:Int,number:Int,body:Bool,centre:XYZ,r:Float
    }
    private struct Configuration {
        var world:simd_float4x4
        var eye:SIMD4<Float>
        var horizontal:SIMD4<Float>
        var vertical:SIMD4<Float>
        var back:SIMD4<Float>
    }
    private enum Fault:Error {case device,shader,mesh}
    private static let program="""
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex {packed_float3 p; packed_float2 uv; uchar4 rgbIndex;};
    struct Camera { float4x4 world; float4 eye,h,v,b; };
    struct Projected {
        float4 pos [[position]];
        float2 uv;
        float3 tint;
        float fog;
        uint sheet [[flat]];
    };
    vertex Projected raceRear(uint id [[vertex_id]],device const Vertex* mesh [[buffer(0)]],
                             constant Camera& cam [[buffer(1)]], constant uint &part [[buffer(2)]]) {
        Vertex a=mesh[id];
        float3 p=float3(a.p);
        if (part==0) p=(cam.world*float4(p,1)).xyz;
        float3 dir=p-cam.eye.xyz;
        float z=dot(dir,cam.b.xyz);
        Projected o;
        float2 uv=float2(dot(dir,cam.h.xyz),dot(dir,cam.v.xyz))*float2(1.1666667,1.6851852);
        o.pos=float4(uv,z*1.00025-.055,z);
        o.fog=smoothstep(46.0,201.0,z);
        o.uv=float2(a.uv);
        o.tint=float3(a.rgbIndex.xyz)/255.0;
        o.sheet=a.rgbIndex.w;
        return o;
    }
    fragment float4 raceMirror(Projected i [[stage_in]], texture2d<half> tiles [[texture(0)]]) {
        constexpr sampler s(filter::linear,address::clamp_to_edge);
        float3 outColor=i.tint;
        if (i.sheet>0) {
            float2 cell=float2(i.sheet%8,i.sheet/8);
            float2 p=(cell+.005+.990*fract(i.uv*float2(1,-1)))*.125;
            half4 tex=tiles.sample(s,p);
            if (tex.a<0.26h) discard_fragment();
            outColor*=float3(tex.rgb);
        }
        outColor=mix(outColor,float3(.587,.685,.738),i.fog*.83);
        return float4(pow(outColor,float3(2.05)),1.);
    }
    """
    private let queue:any MTLCommandQueue
    private let pipeline:any MTLRenderPipelineState
    private let depth:any MTLDepthStencilState
    private let colorMap:any MTLTexture
    private let zBuffer:any MTLTexture
    private let geometry:any MTLBuffer
    private let lists:[Cluster]
    private let targets:[LowLevelTexture]
    let ports:[TextureResource]
    private var last:Double = -2
    private var location=XYZ(repeating:10000)
    private var lastPose=simd_quatf(angle:0,axis:up)
    private let throttle=DispatchSemaphore(value:2)
    init(_ folder:URL) async throws {
        guard let device=MTLCreateSystemDefaultDevice(),let q=device.makeCommandQueue() else {throw Fault.device}
        let lib=try await device.makeLibrary(source:Self.program,options:nil)
        let fc=MTLRenderPipelineDescriptor()
        fc.label="RB · rear cameras"
        fc.vertexFunction=lib.makeFunction(name:"raceRear")
        fc.fragmentFunction=lib.makeFunction(name:"raceMirror")
        fc.colorAttachments[0].pixelFormat = .rgba8Unorm
        fc.depthAttachmentPixelFormat = .depth32Float
        let pipe=try await device.makeRenderPipelineState(descriptor:fc)
        let spec=try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:folder.appendingPathComponent("Rear.json")))
        let bytes=try Data(contentsOf:folder.appendingPathComponent("Rear.bin"),options:.mappedIfSafe)
        guard (1...2200000).contains(spec.vertices),(3...6000000).contains(spec.indices),
              spec.vertices*24+spec.indices*4==bytes.count,
              let buffer=bytes.withUnsafeBytes({raw in device.makeBuffer(bytes:raw.baseAddress!,length:raw.count,options:.storageModeShared)}) else {throw Fault.mesh}
        let start=spec.vertices*24
        var groups=[Cluster]()
        for meta in spec.parts {
            guard meta.first>=0,meta.count>0,meta.first<=spec.indices-meta.count,meta.count%3==0,meta.center.count==3 else {throw Fault.mesh}
            let p=XYZ(meta.center[0],meta.center[1],meta.center[2])
            groups.append(Cluster(first:start+meta.first*4,number:meta.count,body:meta.car,centre:p,r:meta.reach))
        }
        let w=544,h=376
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,width:w,height:h,mipmapped:false)
        desc.storageMode = .private;desc.usage=[.renderTarget]
        let opt=MTLDepthStencilDescriptor();opt.isDepthWriteEnabled=true;opt.depthCompareFunction = .less
        guard let zb=device.makeTexture(descriptor:desc),let test=device.makeDepthStencilState(descriptor:opt) else {throw Fault.device}
        let loader = MTKTextureLoader(device:device)
        let atlas: MTLTexture
        if let livery=BadgeVault.layer(in:folder) {
            let image = try await Task.detached(priority:.userInitiated) {
                try autoreleasepool {try livery.rearAtlas(folder:folder)}
            }.value
            atlas=try await loader.newTexture(cgImage:image,options:[.SRGB:false])
        } else {
            atlas=try await loader.newTexture(URL:folder.appendingPathComponent("Rear.png"),options:[.SRGB:false])
        }
        var surfaces=[LowLevelTexture](),resources=[TextureResource]()
        for _ in 0..<2 {
            let image=try LowLevelTexture(descriptor:.init(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapLevelCount:5,textureUsage:[.renderTarget,.shaderRead]))
            surfaces.append(image)
            resources.append(try await TextureResource(from:image))
        }
        queue=q;pipeline=pipe;geometry=buffer;lists=groups;targets=surfaces;ports=resources
        colorMap=atlas;zBuffer=zb;depth=test
    }
    func redraw(_ s:PitRun,clock:Double) {
        guard s.isInsideCar,s.drive.distance>0.42,clock-last>0.039 || clock<last else {return}
        let at=s.drive.at
        let rot=at.local.inverse
        if simd_distance_squared(at.p,location)<0.003 && abs(simd_dot(rot.vector,lastPose.vector))>0.999985 {return}
        guard let command=queue.makeCommandBuffer(),throttle.wait(timeout:.now()) == .success else {return}
        command.addCompletedHandler { [throttle] _ in throttle.signal() }
        last=clock;location=at.p;lastPose=rot
        var local=simd_float4x4(rot)
        local.columns.3=SIMD4(rot.act(-at.p),1)
        let selected=lists.filter { unit in
            if unit.body {return true}
            let v=rot.act(unit.centre-at.p)
            return v.z > -unit.r && v.z < 196+unit.r && abs(v.x)<v.z*1.24+2*unit.r
        }
        for i in 0..<2 {
            let sign:Float=i==0 ? -1:1
            let g=PitOptics(side:sign)
            let b=unit(XYZ(sign*0.112,-0.071,0.963))
            let h=unit(simd_cross(b,up)),v=unit(simd_cross(h,b))
            var view=Configuration(world:local,eye:SIMD4(g.center,1),horizontal:SIMD4(h,0),vertical:SIMD4(v,0),back:SIMD4(b,0))
            let target=targets[i].replace(using:command)
            let pass=MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture=target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor=MTLClearColorMake(0.46,0.618,0.759,1)
            pass.colorAttachments[0].storeAction = .store
            pass.depthAttachment.texture=zBuffer
            pass.depthAttachment.clearDepth=1;pass.depthAttachment.loadAction = .clear;pass.depthAttachment.storeAction = .dontCare
            guard let enc=command.makeRenderCommandEncoder(descriptor:pass) else {continue}
            enc.setRenderPipelineState(pipeline);enc.setDepthStencilState(depth)
            enc.setVertexBuffer(geometry,offset:0,index:0)
            enc.setVertexBytes(&view,length:MemoryLayout<Configuration>.stride,index:1)
            enc.setFragmentTexture(colorMap,index:0)
            var flag=UInt32.max
            for element in selected {
                let value:UInt32=element.body ? 1:0
                if flag != value {flag=value;enc.setVertexBytes(&flag,length:4,index:2)}
                enc.drawIndexedPrimitives(type:.triangle,indexCount:element.number,indexType:.uint32,indexBuffer:geometry,indexBufferOffset:element.first)
            }
            enc.endEncoding()
            if let blit=command.makeBlitCommandEncoder(){blit.generateMipmaps(for:target);blit.endEncoding()}
        }
        command.commit()
    }
}
