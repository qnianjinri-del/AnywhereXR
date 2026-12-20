import Foundation
import RealityKit
import Metal

@MainActor final class PitShadows {
    let field:ShadowField
    let texture:LowLevelTexture
    private var previous:Float = -1
    private init(data:ShadowField) throws {
        field=data
        texture=try LowLevelTexture(descriptor:.init(pixelFormat:.rgba8Unorm,width:field.w,
                    height:field.h,mipmapLevelCount:7,textureUsage:[.shaderRead,.shaderWrite]))
    }
    static func prepare(_ folder:URL, in rig:Entity,bench:Bool=false) async throws -> PitShadows? {
        let url=folder.appendingPathComponent(bench ? "Stand.pages":"Workshop.pages")
        let data=try await Task.detached(priority:.userInitiated) {try ShadowField(url,bench:bench)}.value
        let owner=try PitShadows(data:data)
        owner.display(0)
        let resource=try await TextureResource(from:owner.texture)
        var mat=UnlitMaterial(applyPostProcessToneMap:false)
        mat.color = .init(tint:.white,texture:.init(resource))
        mat.blending = .transparent(opacity:.init(floatLiteral:1))
        mat.writesDepth=false
        let plane=ModelEntity(mesh:.generatePlane(width:bench ? 5.62:6.64,depth:bench ? 5.62:9.96),materials:[mat])
        plane.name="Softbox · Receiver"
        plane.position=XYZ(0,bench ? 0.014:0.009,bench ? 1.14:0)
        rig.addChild(plane)
        return owner
    }
    func present(wheel:Float,car:Float) {
        display(ShadowField.key(wheel,car))
    }
    func display(_ key:Float) {
        guard previous != key,let pair=field.sample(key),let buffer=field.queue.makeCommandBuffer() else { return }
        buffer.label="Garage · Light transport"
        let next=texture.replace(using:buffer)
        if field.encode(pair,to:next,on:buffer){previous=key}
        buffer.commit()
    }
}
