import RealityKit
import Foundation
import Metal

@MainActor final class PitBoards {
    private let gpu:PitChartGPU
    private let sheet:LowLevelTexture
    private var feed=PitTraces()
    private init(_ renderer:PitChartGPU) throws {
        gpu=renderer
        sheet=try LowLevelTexture(descriptor:.init(pixelFormat:.rgba8Unorm,
            width:PitChartGPU.w,height:PitChartGPU.h,mipmapLevelCount:6,textureUsage:[.shaderRead,.shaderWrite]))
    }
    static func prepare(in room:Entity) async throws ->PitBoards {
        let renderer=try await Task.detached(priority:.utility) {try PitChartGPU()}.value
        let boards=try PitBoards(renderer)
        boards.show(PitRun(),now:0,reset:true)
        let art=try await TextureResource(from:boards.sheet)
        var mat=UnlitMaterial(applyPostProcessToneMap:false)
        mat.color = .init(tint:.white,texture:.init(art))
        mat.blending = .transparent(opacity:.init(floatLiteral:1))
        mat.writesDepth=false
        let face=try await Prop(PitTraces.panels(),name:"P02 · Live channels",material:mat,radius:9)
        room.addChild(face.object)
        return boards
    }
    func show(_ s:PitRun,now:Double,reset:Bool=false) {
        if reset {feed=PitTraces()}
        guard feed.sample(s,now:now,force:reset),let cmd=gpu.queue.makeCommandBuffer() else{return}
        cmd.label="P02 · Instruments"
        _=gpu.encode(feed,to:sheet.replace(using:cmd),on:cmd)
        cmd.commit()
    }
}
