import Foundation
import RealityKit
import simd

/// The cutaway uses the existing engine meshes, including their AO, pivots,
/// fasteners and clearances. It never substitutes a separate movie or mesh.
@MainActor final class CrankBench {
    private struct Unit {
        let node:ModelEntity
        let path:PartFlight
        let motion:PowerStroke.Actuator
        let from:XYZ
        let q:simd_quatf
        let delay:Float
    }
    private let surround=Entity(), liners=Entity(), receiver=Entity()
    private var bearings=[Unit]()
    private var gases=[ModelEntity]()
    private var sampled=PowerStroke.datum
    private var active=false
    private var prior:Float = -1

    private static func shell(_ radius:Float, _ h:Float, curve:Float) -> Surface {
        let n=96,steps=8
        var skin=Surface()
        let start=skin.patch(steps+1,n+1,closed:false)
        for row in 0...steps {
            let v=Float(row)/Float(steps)
            let r=radius*(1+curve*sin(.pi*v))
            for i in 0...n {
                let u=Float(i)/Float(n),a=u*2*Float.pi
                skin.vertices[start+row*(n+1)+i]=Vertex(XYZ(r*sin(a),v*h,r*cos(a)),u,v)
            }
        }
        return skin
    }
    init(train:Entity,parts:[PitStage.Link],coats:Finishes) async throws {
        surround.name="01 · Ancillaries"
        train.addChild(surround)
        for part in parts where PitStage.motorStems.contains(part.rig.family) {
            let path=part.rig
            if let mode=PowerStroke.Actuator(path.name) {
                let (p,q)=path.pose(0)
                bearings.append(Unit(node:part.node,path:path,motion:mode,from:p,q:q,delay:path.start*0.735))
            } else {
                surround.addChild(part.node)
            }
        }
        guard bearings.count==59,surround.children.count==107 else {throw StageFault.art("曲轴传动")}
        func film(_ key:String,_ alpha:Float) async throws->UnlitMaterial {
            var m=UnlitMaterial(applyPostProcessToneMap:false)
            m.color = .init(tint:.white,texture:try await coats.map(key))
            m.blending = .transparent(opacity:.init(floatLiteral:alpha))
            m.writesDepth=false
            m.faceCulling = .none
            return m
        }
        let glass=try await film("Sleeve",0.60)
        let fire=try await film("Pressure",0.926)
        let shadow=try await film("CycleBlank",1)
        let mask=ModelEntity(mesh:.generatePlane(width:5.62,depth:5.62),materials:[shadow])
        mask.position=XYZ(0,0.0132,1.14)
        mask.name="01 · Crank falloff"
        receiver.addChild(mask)
        let scale=PowerStroke.magnify
        let unit=try await Prop(Self.shell(0.0405*scale,0.111*scale,curve:0),name:"Cylinder",material:glass)
        let pulse=try await Prop(Self.shell(0.0376*scale,1,curve:0.042),name:"Expansion",material:fire)
        // Cylinders indicated by an open sleeve. Combustion is a teaching
        // overlay, bounded by the actual instantaneous piston crown height.
        for p in PowerStroke.cylinders {
            let divider=unit.object.clone(recursive:false)
            let flame=pulse.object.clone(recursive:false)
            let q=simd_quatf(from:up,to:p.normal)
            divider.position=PowerStroke.origin+scale*(p.bearing-PowerStroke.main+p.normal*0.053)
            flame.position=PowerStroke.origin+scale*(p.bearing-PowerStroke.main+p.normal*0.1636)
            divider.orientation=q
            flame.orientation=simd_quatf(from:-up,to:p.normal)
            flame.isEnabled=false
            liners.addChild(divider);liners.addChild(flame)
            gases.append(flame)
        }
        train.addChild(liners);train.addChild(receiver)
        liners.isEnabled=false;receiver.isEnabled=false
    }
    private func visibility(_ node:Entity,_ a:Float) {
        if node.isEnabled != (a>0.003) {node.isEnabled=a>0.003}
        if a<0.997 && a>0.003 {
            node.components.set(OpacityComponent(opacity:a))
        } else {
            node.components.remove(OpacityComponent.self)
        }
    }
    func set(_ s:PitRun) {
        let u=s.section
        if u<=0 && !active {return}
        if prior != u {
            visibility(surround,1-smooth(0,0.263,u))
            visibility(liners,smooth(0.78,0.921,u))
            visibility(receiver,smooth(0.19,0.79,u))
            prior=u
        }
        if u<=0 {
            for unit in bearings {
                let (p,q)=unit.path.pose(s.car)
                unit.node.transform=Transform(scale:XYZ(repeating:1),rotation:q,translation:p)
            }
            active=false;return
        }
        active=true
        for (i,p) in PowerStroke.cylinders.enumerated() {
            let stroke=p.stroke(s.angle)
            sampled[i]=stroke
            guard u>0.78 else {continue}
            let e=gases[i]
            let on=stroke.spark>0.013
            if e.isEnabled != on {e.isEnabled=on}
            if on {
                let height=max(0.001,0.1636-stroke.height-0.0232)*PowerStroke.magnify
                e.scale=XYZ(1,height,1)
                e.components.set(OpacityComponent(opacity:min(1,stroke.spark)))
            }
        }
        for part in bearings {
            let (p,q)=part.motion.at(s.angle,states:sampled,pivot:part.path.origin)
            let a=smooth(part.delay,0.652+part.delay*0.67,u)
            let size=1+(PowerStroke.magnify-1)*a
            let target=PowerStroke.origin+(p-PowerStroke.main)*PowerStroke.magnify
            let lift=up*(0.42*a*(1-a))
            let pos=part.from+(target-part.from)*a+lift
            let rot=a>=1 ? q:simd_slerp(part.q,q,a)
            part.node.transform=Transform(scale:XYZ(repeating:size),rotation:rot,translation:pos)
        }
    }
}
