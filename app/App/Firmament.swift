import Foundation
import RealityKit
import MetalKit
import simd

/// Two-rate lighting cache. Head tracking always renders the actual spherical
/// cap in both eyes. The inexpensive cache is used while the user scrubs time.
/// High resolution writes go to private storage until every scanline is ready.
@MainActor final class Firmament {
    private final class Exposures {
        let backend:SkyPipeline
        let slab:any MTLTexture
        let trim:any MTLTexture
        var following=false
        var pending:(any MTLCommandBuffer)?
        var row=0
        var frozen=SIMD4<Float>.zero
        init(_ pipe:SkyPipeline,n:Int) throws {
            backend=pipe
            let s=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm_srgb,width:n,height:n,mipmapped:false)
            s.usage=[.shaderWrite,.shaderRead];s.storageMode = .private
            guard let tex=pipe.device.makeTexture(descriptor:s) else {throw SkyBuildError.device}
            slab=tex
            s.width=1792;s.height=1792
            guard let quick=pipe.device.makeTexture(descriptor:s) else {throw SkyBuildError.device}
            trim=quick
        }
        var free:Bool {
            guard let pending else{return true}
            return pending.status == .completed || pending.status == .error
        }
    }
    let frame=Entity()
    private var planet:Prop?
    private var stellar:Prop?
    private var grains:Prop?
    private let job:Exposures
    private let full:LowLevelTexture
    private let scrub:LowLevelTexture
    private var steady=UnlitMaterial(applyPostProcessToneMap:false)
    private var moving=UnlitMaterial(applyPostProcessToneMap:false)
    private var high=true
    private var changed:Double = -900
    private var lastPhase:Float = -0.445
    private var displayed:Float = -0.445
    private var currentAge:Float = -10
    private var stalled=false
    private let n=4608
    init(_ folder:URL) async throws {
        let pipe=try await Task.detached(priority:.userInitiated){try SkyPipeline(folder)}.value
        job=try Exposures(pipe,n:n)
        full=try LowLevelTexture(descriptor:.init(pixelFormat:.rgba8Unorm_srgb,width:n,height:n,textureUsage:[.shaderRead,.shaderWrite]))
        scrub=try LowLevelTexture(descriptor:.init(pixelFormat:.rgba8Unorm_srgb,width:1792,height:1792,textureUsage:[.shaderRead,.shaderWrite]))
        let a=try await TextureResource(from:full),b=try await TextureResource(from:scrub)
        let photo=try await TextureResource(contentsOf:folder.appendingPathComponent("Aster.jpg"),options:.init(semantic:.color))
        guard let cb=pipe.queue.makeCommandBuffer() else {throw SkyBuildError.render}
        try pipe.encode(full.replace(using:cb),on:cb,time:SIMD4(-0.445,0,0,0))
        cb.commit();job.pending=cb
        steady.color = .init(texture:.init(a)); steady.blending = .transparent(opacity:.init(floatLiteral:1))
        steady.faceCulling = .none;steady.writesDepth=false
        moving=steady;moving.color = .init(texture:.init(b))
        var night=UnlitMaterial(applyPostProcessToneMap:false)
        night.faceCulling = .none
        night.color = .init(tint:.white,texture:.init(photo))
        let sky=try await Prop(Self.starShell(),name:"Stellar parallax",material:night,radius:800)
        stellar=sky;frame.addChild(sky.object)
        var light=UnlitMaterial(applyPostProcessToneMap:false);light.faceCulling = .none
        light.color = .init(tint:.init(red:0.85,green:0.91,blue:1,alpha:1))
        let points=try await Prop(Self.starSet(folder),name:"Bayer",material:light,radius:789)
        grains=points;frame.addChild(points.object)
        let cap=try await Prop(Self.limb(),name:"Terra · 23°30′",material:steady,radius:472)
        planet=cap;frame.addChild(cap.object)
    }
    nonisolated private static func limb()->Surface {
        var p=Surface()
        let sectors=336, radii=206
        p.patch(radii+1,sectors)
        let h=Celestial.horizon
        for i in 0...radii {
            let f=Float(i)/Float(radii-30)
            let theta=i>radii-30 ? h+(Celestial.extent-h)*Float(i-radii+30)/30 : h*(1-(1-f)*(1-f))
            let d=Celestial.intersect(theta)
            for j in 0..<sectors {
                let a=tau*Float(j)/Float(sectors)
                let s=SIMD2<Float>(cos(a),sin(a))*theta
                let q=Celestial.direction(s)*d
                let uv=s/(2*Celestial.extent)+0.5
                p.vertices[i*sectors+j]=Vertex(q,uv.x,uv.y)
            }
        }
        return p
    }
    nonisolated static func starDirection(_ u:Float,_ v:Float)->XYZ {
        let a=(u-0.5)*tau,h=(v-0.5)*Float.pi
        return XYZ(sin(a)*cos(h),sin(h),-cos(a)*cos(h))
    }
    nonisolated private static func starShell()->Surface {
        var p=Surface()
        let m=192,n=100
        p.patch(n+1,m+1,closed:false)
        for j in 0...n {for i in 0...m {
            let u=Float(i)/Float(m), v=Float(j)/Float(n)
            p.vertices[j*(m+1)+i]=Vertex(starDirection(u,v)*772,u,v)
        }}
        return p
    }
    nonisolated private static func starSet(_ folder:URL)throws->Surface {
        var p=Surface()
        let raw=try Data(contentsOf:folder.appendingPathComponent("Bayer.f32"))
        guard raw.count%12==0,raw.count<120000 else {throw SkyBuildError.resources}
        raw.withUnsafeBytes { buf in
            let item=buf.bindMemory(to:Float.self)
            for i in stride(from:0,to:item.count,by:3) {
                let c=starDirection(item[i],1-item[i+1])
                let r:Float=0.102+pow(item[i+2],4)*0.288
                let a=unit(simd_cross(c,up))*r, b=unit(simd_cross(c,a))*r
                let start=p.pad(4)
                p.vertices[start]=Vertex(c*748+a)
                p.vertices[start+1]=Vertex(c*748+b)
                p.vertices[start+2]=Vertex(c*748-a)
                p.vertices[start+3]=Vertex(c*748-b)
                p.quad(start,start+1,start+2,start+3)
            }
        }
        return p
    }
    private func present(_ big:Bool){
        if big==high {return}
        high=big
        planet?.object.model?.materials=[big ? steady:moving]
    }
    func tick(_ sun:Float,eye:XYZ,age:Float,reduced:Bool,now:Double) {
        frame.position=eye
        if abs(lastPhase-sun)>0.0003 {changed=now;lastPhase=sun}
        guard !stalled,job.free else{return}
        let fast=(now-changed<0.163 && abs(sun-displayed)>0.0009) || job.following
        let time:Float=reduced ? 0:age
        let phase=SIMD4<Float>(sun,0.14*sin(time*0.0021),time,0)
        if fast && !job.following {
            // Keep presenting the last complete exposure as the new one is tiled.
            job.row=0;job.following=true
        }
        if !fast && job.row==0 && high && abs(sun-displayed)<0.001 && (abs(time-currentAge)<1.65 || reduced) {return}
        guard let command=job.backend.queue.makeCommandBuffer() else {return}
        do {
            if job.row==0 {job.frozen=phase}
            let scratch=fast ? job.trim:job.slab
            let size=scratch.width
            let rows=min(fast ? 448:144,size-job.row)
            job.frozen.w=Float(job.row)
            try job.backend.encode(scratch,on:command,time:job.frozen,rows:rows)
            job.row+=rows
            if job.row==size {
                let dst=(fast ? scrub:full).replace(using:command)
                guard let blit=command.makeBlitCommandEncoder() else {throw SkyBuildError.render}
                blit.copy(from:scratch,to:dst);blit.endEncoding()
                displayed=job.frozen.x
                if !fast {currentAge=job.frozen.z}
                job.row=0;job.following=false
                command.commit();present(!fast)
            } else {command.commit()}
            job.pending=command
        } catch {stalled=true}
    }
}
