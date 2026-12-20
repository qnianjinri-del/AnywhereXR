import Foundation
import RealityKit

@MainActor final class PitShower {
    private var field:Shower
    private let painter:Prop
    private var last:Double = -1
    private init(_ field:Shower,_ painter:Prop) { self.field=field;self.painter=painter }
    static func prepare(_ stock:Finishes,in rig:Entity) async throws ->PitShower {
        var mat=UnlitMaterial(applyPostProcessToneMap:false)
        mat.color = .init(tint:.white,texture:try await stock.map("Spray"))
        mat.blending = .transparent(opacity:.init(floatLiteral:0.56))
        mat.faceCulling = .none
        mat.writesDepth=false
        let field=Shower()
        let node=try await Prop(field.mesh,name:"P02 · Under floodlights",material:mat,radius:34)
        rig.addChild(node.object)
        return PitShower(field,node)
    }
    func show(_ time:Double,seconds:Float,reduced:Bool) {
        if painter.object.isEnabled == reduced {painter.object.isEnabled = !reduced}
        if reduced || time-last<0.009 {return}
        field.update(seconds)
        painter.refresh(field.mesh)
        last=time
    }
}
