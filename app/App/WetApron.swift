import Foundation
import RealityKit
import simd
import Metal

@MainActor final class WetApron {
    private let field:ApronField
    private let texture:LowLevelTexture
    private var lastEye:XYZ?
    private var lastLamp:Float = -10
    private var lastTime:Double = -1
    private init(field:ApronField) throws {
        self.field=field
        texture=try LowLevelTexture(descriptor:.init(pixelFormat:.rgba8Unorm,
            width:ApronField.width,height:ApronField.height,mipmapLevelCount:8,
            textureUsage:[.shaderRead,.shaderWrite]))
    }
    static func prepare(_ dir:URL,root:Entity) async throws ->WetApron {
        let engine=try await Task.detached(priority:.utility){
            try ApronField(dir.appendingPathComponent("Wake.p02"))
        }.value
        let film=try WetApron(field:engine)
        film.set(PitView.cockpit.eye,lamp:0,time:0)
        let resource=try await TextureResource(from:film.texture)
        var wet=UnlitMaterial(applyPostProcessToneMap:false)
        wet.color = .init(tint:.white,texture:.init(resource))
        wet.blending = .transparent(opacity:.init(floatLiteral:1))
        wet.writesDepth=false
        var surface=Surface()
        _ = surface.patch(97,2,closed:false)
        for i in 0...96 {
            let t=Float(i)/96
            let z:Float = -7.835*pow(64.5/7.835,t)
            for j in 0..<2 {
                surface.vertices[2*i+j]=Vertex(XYZ(j==0 ? -4.25:4.25,-0.008,z),Float(j),t)
            }
        }
        let glass=try await Prop(surface,name:"P02 · Wet apron",material:wet,radius:65)
        root.addChild(glass.object)
        return film
    }
    func set(_ eye:XYZ,lamp:Float,time:Double) {
        guard finite3(eye), lamp.isFinite else {return}
        if lamp == lastLamp,let lastEye {
            if time-lastTime<0.039 || simd_distance(lastEye,eye)<0.008 {return}
        }
        guard let cmd=field.queue.makeCommandBuffer() else {return}
        cmd.label="P02 · Water film"
        let frame=texture.replace(using:cmd)
        if field.encode(eye,lights:lamp,to:frame,on:cmd) {
            lastEye=eye;lastLamp=lamp;lastTime=time
        }
        cmd.commit()
    }
}
