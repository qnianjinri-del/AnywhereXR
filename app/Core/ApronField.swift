import Foundation
import Metal
import simd

/// A narrow film of water above the tarmac. The two immutable maps store microfacet
/// slopes/wetness and incident light seen from a mirrored observer under pit exit.
/// Reprojection follows the viewer. Real meshes occlude the plane in both eyes.
struct ApronField: @unchecked Sendable {
    enum Fault: Error { case bytes, device, shader }
    static let width=1024,height=2048,viewWidth=2112,viewHeight=768
    let device:any MTLDevice
    let queue:any MTLCommandQueue
    private let surface:any MTLTexture
    private let view:any MTLTexture
    private let pipeline:any MTLComputePipelineState
    static let program="""
    #include <metal_stdlib>
    using namespace metal;
    kernel void waterFilm(texture2d<half,access::read> scan [[texture(0)]],
                          texture2d<half,access::sample> sky [[texture(1)]],
                          texture2d<half,access::write> dest [[texture(2)]],
                          constant float4 &observer [[buffer(0)]],
                          uint2 p [[thread_position_in_grid]]) {
        uint w = dest.get_width(), h = dest.get_height();
        if (p.x >= w || p.y >= h) return;
        float2 uv = (float2(p) + .5f) / float2(w,h);
        float t = 1.0f - uv.y;
        float z = 7.835f * powr(64.5f / 7.835f, t);
        float x = (uv.x - .5f) * 8.50f;
        half4 survey = scan.read(p);
        float wet = float(survey.b);
        float3 eye = observer.xyz;
        float3 ray = float3(x-eye.x, eye.y+.011f, z+eye.z);
        float slope = mix(1.37f,.616f,wet);
        ray.xy += float2(float(survey.x)-.5f,float(survey.y)-.5f)*float2(.084f,.156f)*slope*ray.z;
        // Perspective of the 36 mm-wide virtual sensor with its 32 mm lens.
        float cy=.992167f, sy=.124884f;
        float d = max(1.f,ray.z*cy+ray.y*sy);
        float2 dir = float2(ray.x, ray.z*sy-ray.y*cy);
        float2 st = .5f + dir * float2(.8888889f,2.4444444f)/d;
        constexpr sampler bilinear(coord::normalized, address::clamp_to_edge, filter::linear);
        float3 c = float3(sky.sample(bilinear,st).rgb);
        float strength = (.14f+.55f*wet*wet) * (.698f+.548f*float(survey.a));
        float beam = exp(-pow(abs((z-15.89f)/2.024f),2.f)-pow(abs((x+.18f)/2.32f),2.f));
        float3 lamp = observer.w<0 ? float3(.045f,1.f,.411f) : float3(1.f,.062f,.011f);
        c += (.27f*abs(observer.w))*beam*lamp;
        strength *= smoothstep(.0f,.071f,min(min(st.x,1.f-st.x),min(st.y,1.f-st.y)));
        strength *= smoothstep(7.856f,8.37f,z)*(1.f-smoothstep(51.f,63.f,z))*(1.f-smoothstep(3.078f,3.42f,abs(x)));
        // The paint has a rougher, more diffuse response than the wheel tracks.
        strength *= 1.f-.57f*(1.f-smoothstep(.125f,.184f,abs(abs(x)-2.283f)));
        float fresnel = .65f+.35f*powr(max(0.01f,1.f-abs(eye.y/d)),3.f);
        float amount = clamp(strength*fresnel,0.f,.68f);
        dest.write(half4(half3(c),half(amount)),p);
    }
    """
    init(_ file:URL) throws {
        let bytes=try Data(contentsOf:file,options:.mappedIfSafe)
        let n=Self.width*Self.height*4
        guard bytes.count==20+n+Self.viewWidth*Self.viewHeight*4,
              bytes.prefix(20).withUnsafeBytes({p in (0..<5).map{Int(p.loadUnaligned(fromByteOffset:$0*4,as:UInt32.self))} })
                == [0x5054524B,Self.width,Self.height,Self.viewWidth,Self.viewHeight] else { throw Fault.bytes }
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else {throw Fault.device}
        self.device=device
        self.queue=queue
        func make(_ w:Int,_ h:Int,_ start:Int)throws->any MTLTexture {
            let settings=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:false)
            settings.usage=[.shaderRead]
            settings.storageMode = .shared
            guard let tex=device.makeTexture(descriptor:settings) else {throw Fault.device}
            bytes.withUnsafeBytes { p in
                tex.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,
                            withBytes:p.baseAddress!.advanced(by:start),bytesPerRow:w*4)
            }
            return tex
        }
        surface=try make(Self.width,Self.height,20)
        view=try make(Self.viewWidth,Self.viewHeight,20+n)
        let library=try device.makeLibrary(source:Self.program,options:nil)
        guard let f=library.makeFunction(name:"waterFilm") else {throw Fault.shader}
        pipeline=try device.makeComputePipelineState(function:f)
    }
    func encode(_ eye:SIMD3<Float>,lights:Float,to output:any MTLTexture,on buffer:any MTLCommandBuffer)->Bool {
        guard eye.x.isFinite,eye.y.isFinite,eye.z.isFinite,lights.isFinite,
              output.width==Self.width,output.height==Self.height,let enc=buffer.makeComputeCommandEncoder() else{return false}
        var p=SIMD4<Float>(eye,min(1,max(-1,lights)))
        enc.setComputePipelineState(pipeline)
        enc.setTexture(surface,index:0)
        enc.setTexture(view,index:1)
        enc.setTexture(output,index:2)
        enc.setBytes(&p,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
        let x=min(32,pipeline.threadExecutionWidth)
        let y=max(1,min(8,pipeline.maxTotalThreadsPerThreadgroup/x))
        enc.dispatchThreadgroups(.init(width:(Self.width+x-1)/x,height:(Self.height+y-1)/y,depth:1),
                                   threadsPerThreadgroup:.init(width:x,height:y,depth:1))
        enc.endEncoding()
        if output.mipmapLevelCount>1,let m=buffer.makeBlitCommandEncoder(){
            m.generateMipmaps(for:output)
            m.endEncoding()
        }
        return true
    }
}
