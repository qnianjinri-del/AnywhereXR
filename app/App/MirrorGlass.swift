import Foundation
import RealityKit
import simd

@MainActor final class MirrorGlass {
    let optics:PitOptics
    private let pane:Prop
    private var surface=Surface()
    private var last:XYZ?
    private var moving=false
    private let reflection:any Material
    private let live:any Material
    init(side:Float,coatings:Finishes,root:Entity,feed:TextureResource) async throws {
        optics=PitOptics(side:side)
        let name=side<0 ? "ReflectPort":"ReflectStarboard"
        var glass=UnlitMaterial()
        glass.color = .init(tint:.init(red:0.90,green:0.962,blue:1,alpha:1),texture:try await coatings.map(name))
        reflection=glass
        var virtual=UnlitMaterial(applyPostProcessToneMap:false)
        virtual.color = .init(tint:.init(red:0.898,green:0.951,blue:0.999,alpha:1),texture:.init(feed))
        live=virtual
        _ = optics.image(from:PitView.cockpit.eye,into:&surface)
        pane=try await Prop(surface,name:name,material:glass,radius:1.5)
        pane.object.isEnabled=false
        root.addChild(pane.object)
    }
    func update(using eye:XYZ?,run:PitRun?=nil,clock:Double=0) {
        guard let eye else {
            if pane.object.isEnabled {pane.object.isEnabled=false}
            last=nil
            return
        }
        let rolling = (run?.drive.distance ?? 0)>0.42
        if rolling != moving {
            moving=rolling
            pane.object.model?.materials=[rolling ? live:reflection]
        }
        if let last,simd_distance(last,eye)<0.0008 {return}
        let available=optics.image(from:eye,into:&surface)
        if available > -0.025 {
            pane.refresh(surface)
            if !pane.object.isEnabled {pane.object.isEnabled=true}
        } else if pane.object.isEnabled {pane.object.isEnabled=false}
        last=eye
    }
}
