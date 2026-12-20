import Foundation
import RealityKit
import simd

/// ModelEntity instances share the workshop's immutable mesh resources and
/// texture resources. No geometry or simulator cameras are baked into this view.
@MainActor final class DetailStage {
    private struct Tile {
        let track:DetailGroup.Track
        let node:ModelEntity
        let rest:XYZ
    }
    private let holder=Entity()
    private var references:[String:PitStage.Link]=[:]
    private var plans:[DetailGroup:DetailRig]=[:]
    private var parts:[Tile]=[]
    private var active:DetailRig?
    private var previous=XYZ(repeating:300)
    private let probe:Entity
    init(room:Entity,links:[PitStage.Link],light:Entity) throws {
        probe=light
        let keys=Set(DetailGroup.allCases.flatMap{$0.flights.map(\.key)})
        var limits=[String:DetailRig.Box]()
        for ref in links where keys.contains(ref.rig.name) {
            let k=ref.rig.name
            guard references[k]==nil,let geometry=ref.node.model?.mesh else {throw StageFault.art(k)}
            references[k]=ref
            let bounds=geometry.bounds
            let o=ref.rig.origin
            limits[k]=DetailRig.Box(low:o+bounds.min,high:o+bounds.max)
        }
        for g in DetailGroup.allCases {
            guard let plan=DetailRig(g,boxes:limits) else {throw StageFault.art("检视 "+g.rawValue)}
            plans[g]=plan
        }
        holder.name="01 · Detail"
        holder.isEnabled=false
        holder.position=DetailRig.centre
        room.addChild(holder)
    }
    func select(_ group:DetailGroup) {
        clear()
        guard let plan=plans[group] else {return}
        holder.scale=XYZ(repeating:plan.scale)
        for track in plan.layout {
            guard let part=references[track.key] else {continue}
            let m=part.node.clone(recursive:false)
            m.name="01 · "+track.key
            m.components.remove(OpacityComponent.self)
            m.components.set(ImageBasedLightReceiverComponent(imageBasedLight:probe))
            m.transform=Transform()
            m.isEnabled=true
            holder.addChild(m)
            parts.append(Tile(track:track,node:m,rest:part.rig.origin-plan.focus))
        }
        active=plan
        show(0,0,0)
        holder.isEnabled=true
    }
    func clear() {
        guard active != nil else {return}
        holder.isEnabled=false
        for item in parts {item.node.removeFromParent()}
        parts.removeAll(keepingCapacity:true)
        previous=XYZ(repeating:300)
        active=nil
    }
    func show(_ yaw:Float,_ elevation:Float,_ aperture:Float) {
        guard let plan=active else {return}
        if previous.x != yaw || previous.y != elevation {holder.orientation=plan.turn(yaw,elevation)}
        if previous.z != aperture {
            for item in parts {item.node.position=item.rest+item.track.offset(aperture)}
        }
        previous=XYZ(yaw,elevation,aperture)
    }
}
