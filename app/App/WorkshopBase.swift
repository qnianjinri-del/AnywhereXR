import Foundation
import RealityKit
import simd
import UIKit

/// An opaque undercoat for cold shader transitions. It uses the same mesh,
/// texture bindings, current articulation, viewer position and stereo projection.
/// The lit surface sits just in front of it. No image cutout or billboard.
@MainActor final class WorkshopBase {
    private struct Skin {
        var source:ModelEntity, backing:ModelEntity
    }
    private let basis=Entity()
    private var layers=[Skin]()
    private var coldStart:Double?
    private var opening=false
    private var previous:Double?
    private var stable=0
    private let inset:Float=0.0065
    init(_ root:Entity) {
        basis.name="Enamel · solid undercoat"
        basis.scale=XYZ(repeating:1+inset)
        basis.isEnabled=false
        root.addChild(basis)
    }
    func finish(_ entity:ModelEntity) {
        guard let model=entity.model else {return}
        var surface=[any Material]()
        var opaque=false
        for raw in model.materials {
            if let source=raw as? PhysicallyBasedMaterial {
                var tint=UnlitMaterial(applyPostProcessToneMap:false)
                tint.color = .init(tint:source.baseColor.tint,texture:source.baseColor.texture)
                switch source.blending {
                case .transparent:
                    tint.blending = .transparent(opacity:.init(floatLiteral:0.001))
                    tint.writesDepth=false
                default:opaque=true
                }
                surface.append(tint)
            } else if let unlit=raw as? UnlitMaterial {
                switch unlit.blending {
                case .transparent:break
                default:opaque=true
                }
                surface.append(unlit)
            } else {surface.append(raw)}
        }
        guard opaque else{return}
        let copy=ModelEntity(mesh:model.mesh,materials:surface)
        copy.name="Thin coat · "+entity.name
        copy.components.set(DynamicLightShadowComponent(castsShadow:false))
        basis.addChild(copy)
        layers.append(Skin(source:entity,backing:copy))
    }
    func stop() {
        basis.isEnabled=false
        opening=false
        coldStart=nil
        previous=nil
        stable=0
    }
    func willEnter(eye:XYZ) {
        opening=true
        basis.isEnabled=true
        align(eye)
    }
    private func align(_ eye:XYZ) {
        basis.position = -eye*inset
        guard let root=basis.parent else {return}
        for coating in layers {
            let child=coating.source
            let enabled=child.isEnabled
            if coating.backing.isEnabled != enabled {coating.backing.isEnabled=enabled}
            if enabled {
                coating.backing.transform=Transform(matrix:child.transformMatrix(relativeTo:root))
            }
        }
    }
    func update(clock:Double,eye:XYZ,view:PitView) {
        if opening {
            if coldStart==nil {coldStart=clock}
            if let previous,clock-previous<0.074 {stable+=1}else{stable=0}
            previous=clock
            let elapsed=clock-(coldStart ?? clock)
            if (elapsed>1.55 && stable>15) || elapsed>3.3 || view != .arrival {opening=false}
        }
        let active=opening
        if basis.isEnabled != active {basis.isEnabled=active}
        if active {align(eye)}
    }
}
