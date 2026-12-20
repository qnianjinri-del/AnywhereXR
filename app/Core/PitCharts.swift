import Foundation
import Metal
import simd

/// The instrument wall uses local P–02 state only. Pairs of monitors share a
/// single atlas. Frozen channels consume no updates while the visitor explores.
struct PitTraces {
    static let length=160
    private(set) var assembly=[SIMD4<Float>](repeating:.zero,count:length)
    private(set) var power=[SIMD4<Float>](repeating:.zero,count:length)
    private(set) var bands:[Float]=[1,0,0,0,0,0,0,0]
    private var prev:Double = -100
    private var lastAssembly:Double = -100
    private var lastPower:Double = -100
    mutating func sample(_ run:PitRun,now:Double,force:Bool=false)->Bool {
        guard now.isFinite, force || now-prev >= 1.0/15 else {return false}
        let w=run.wheel,c=run.car
        // FLAxle, FLDisc, FLRim, FLClamp, FLSlick, FLLock, cooler links, rear flap.
        let values:[Float]=[1,smooth(0,0.27,w),smooth(0.31,0.82,w),smooth(0.18,0.44,w),
                            smooth(0.31,0.82,w),smooth(0.68,1,w),smooth(0.032,0.34,c),smooth(0.661,1,c)]
        if run.active || values != bands || run.hint>0.025 { lastAssembly=now }
        if run.step == .ignition { lastPower=now }
        let travel=now-lastAssembly<0.415, motor=now-lastPower<0.59
        guard travel || motor || force else {return false}
        prev=now;bands=values
        if travel {
            assembly.removeFirst()
            assembly.append(SIMD4(w,c,run.hint,1))
        }
        if motor {
            power.removeFirst()
            // The car remains in neutral. ERS reserve is the same 100% as on the LCD.
            power.append(SIMD4(run.rpm/13900,run.throttle,1,1))
        }
        return true
    }
    static func panels()->Surface {
        var face=Surface()
        func screen(_ side:Float,_ z:Float,_ box:SIMD4<Float>,_ tile:SIMD4<Float>) {
            let base=face.pad(4)
            face.quad(base,base+1,base+2,base+3)
            for i in 0..<4 {
                let right=i==1 || i==2,top=i>=2
                let u=(right ? box.z:box.x)/1920
                let v=(top ? box.y:box.w)/1080
                let p=XYZ(side*6.3952,1.719+(0.5-v)*0.951,z+side*(u-0.5)*1.684)
                face.vertices[base+i]=Vertex(p,(right ? tile.z:tile.x)/1536,1-(top ? tile.y:tile.w)/768)
            }
        }
        for side:Float in [-1,1] {
            let centre:Float=side>0 ? -0.003:-1.506
            screen(side,centre,SIMD4(1450,248,1839,974),SIMD4(1159,18,1527,744))
            screen(side,centre,SIMD4(76,814,1192,1006),SIMD4(16,479,1136,671))
            screen(side,side>0 ? -1.896:0.387,SIMD4(70,233,1850,633),SIMD4(16,16,1136,416))
        }
        return face
    }
}

struct PitChartGPU: @unchecked Sendable {
    let device:any MTLDevice
    let queue:any MTLCommandQueue
    private let state:any MTLComputePipelineState
    static let w=1536,h=768
    static let code="""
    #include <metal_stdlib>
    using namespace metal;
    float3 monitor(float2 q,constant float4 *data,float height) {
        float2 t=clamp(q/float2(1120,height),0.f,1.f);
        float2 grid=abs(fract(t*float2(12,5)+0.5f)-0.5f);
        float3 base=float3(.004,.010,.017)+float3(.012,.022,.027)*(1.f-smoothstep(.003f,.019f,min(grid.x,grid.y)));
        float u=t.x*159.f;
        int k=min(int(u),158);
        float3 gain=mix(data[k],data[k+1],u-float(k)).xyz;
        float3 center=.92f-.84f*gain;
        float3 slope=(data[k+1].xyz-data[k].xyz)*height*.84f/7.f;
        float3 dist=abs(center-t.y)*height/sqrt(1.f+min(12.f,slope*slope));
        float3 alpha=1.f-smoothstep(1.5f,3.6f,dist);
        alpha+=.24f*exp(-.18f*dist);
        float3 c=base+float3(.12,.8,.69)*alpha.x+float3(1,.202,.035)*alpha.y+float3(.75,.622,.25)*alpha.z;
        if(t.x>.988f) c+=float3(.09,.16,.14)*(1.f-smoothstep(0.f,.003f,abs(t.x-.993f)));
        return c;
    }
    kernel void charts(texture2d<half,access::write> tile [[texture(0)]],
                     constant float *bands [[buffer(0)]],
                     constant float4 *grip [[buffer(1)]],
                     constant float4 *engine [[buffer(2)]],
                     uint2 p [[thread_position_in_grid]]) {
        if(p.x>=1536 || p.y>=768)return;
        float3 c=float3(.004,.010,.017);
        float a=1.f;
        if (p.x>=1150) {
            float x=(float(p.x)-1159.f)*389.f/368.f-7.f;
            float y=float(p.y)-18.f-17.f;
            if(y>=0 && y<694 && x>=0 && x<376) {
                int row=int(y/94.f);
                if(row<8 && fmod(y,94.f)<36.f && fmod(x,19.f)<12.f) {
                    bool lit=(int(x/19.f)<int(round(20.f*bands[row])));
                    c=lit ? (bands[row]>.999f ? float3(.094,.791,.656):float3(1,.193,.038)):float3(.022,.046,.073);
                }
            }
        } else if(p.y<446) {
            if(engine[159].w>.5f) c=monitor(float2(p)-float2(16,16),engine,400.f);
            else a=0.f;
        } else {
            if(grip[159].w>.5f) c=monitor(float2(p)-float2(16,479),grip,192.f);
            else a=0.f;
        }
        tile.write(half4(half3(c*a),half(a)),p);
    }
    """
    init() throws {
        guard let d=MTLCreateSystemDefaultDevice(),let q=d.makeCommandQueue() else {throw StageFault.art("P02 · 仪表")}
        device=d;queue=q
        let lib=try d.makeLibrary(source:Self.code,options:nil)
        guard let f=lib.makeFunction(name:"charts") else {throw StageFault.art("P02 · 仪表")}
        state=try d.makeComputePipelineState(function:f)
    }
    func encode(_ feed:PitTraces,to tile:any MTLTexture,on cmd:any MTLCommandBuffer)->Bool {
        guard tile.width==Self.w,tile.height==Self.h,let e=cmd.makeComputeCommandEncoder() else{return false}
        e.setComputePipelineState(state)
        e.setTexture(tile,index:0)
        feed.bands.withUnsafeBytes{e.setBytes($0.baseAddress!,length:$0.count,index:0)}
        feed.assembly.withUnsafeBytes{e.setBytes($0.baseAddress!,length:$0.count,index:1)}
        feed.power.withUnsafeBytes{e.setBytes($0.baseAddress!,length:$0.count,index:2)}
        let x=min(32,state.threadExecutionWidth)
        let y=min(8,max(1,state.maxTotalThreadsPerThreadgroup/x))
        e.dispatchThreadgroups(.init(width:(Self.w+x-1)/x,height:(Self.h+y-1)/y,depth:1),threadsPerThreadgroup:.init(width:x,height:y,depth:1))
        e.endEncoding()
        if tile.mipmapLevelCount>1,let copy=cmd.makeBlitCommandEncoder(){copy.generateMipmaps(for:tile);copy.endEncoding()}
        return true
    }
}
