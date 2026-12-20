import Foundation
import RealityKit
import UIKit
import simd

@MainActor final class FirstStone {
    let handle=Entity()
    let path: StoneRoute
    private let sculpture: Prop
    private let guidance: Prop
    private var points=Surface()
    private var enabled=false
    private var prior:Float = -1
    private let sectors=136
    private let flecks=82

    init(parent: Entity,swatch: Swatches) async throws {
        path=try StoneRoute(Art.folder)
        let m=try await swatch.surface("West")
        sculpture=try await Prop("West",material:m)
        swatch.register(sculpture.object,key:"West",material:m)
        sculpture.object.position = -path.home
        handle.addChild(sculpture.object)
        handle.name="初石"
        // Only the exact moving pivot takes a targeted gesture. There is no
        // dynamic body or contact response with a room, hand or real wall.
        let shape=ShapeResource.generateBox(size:XYZ(1.61,1.30,1.30))
        handle.components.set(CollisionComponent(shapes:[shape],isStatic:false,
            filter:CollisionFilter(group:[],mask:[])))
        parent.addChild(handle)
        for _ in 0..<2 { points.patch(sectors,2,closed:false) }
        for _ in 0..<flecks { points.lozenge() }
        var gilding=UnlitMaterial(applyPostProcessToneMap:false)
        gilding.color = .init(tint:UIColor(red:1,green:0.778,blue:0.253,alpha:1))
        gilding.faceCulling = .none
        gilding.blending = .transparent(opacity:.init(floatLiteral:0.94))
        gilding.writesDepth=false
        guidance=try await Prop(points,name:"金缕",material:gilding,radius:26)
        parent.addChild(guidance.object)
        reset()
    }
    func reserve() -> ModelEntity? {
        guard sculpture.object.model?.materials.first is ShaderGraphMaterial else { return nil }
        let base=sculpture.object.clone(recursive:false)
        base.name="Base_West"
        return base
    }
    func reset() {
        prior = -1
        apply(Restoration(),study:Study(),clock:0,reduced:false,access:false)
    }
    func apply(_ book: Restoration,study: Study,clock:Float,reduced:Bool,access:Bool) {
        let pose=book.finished ? study.pose(path:path) : path.raised(book.lift)
        handle.position=pose.p; handle.orientation=pose.r
        if enabled != access {
            enabled=access
            if enabled {
                handle.components.set(InputTargetComponent(allowedInputTypes:.all))
                handle.components.set(HoverEffectComponent())
            } else {
                handle.components.remove(InputTargetComponent.self)
                handle.components.remove(HoverEffectComponent.self)
            }
        }
        let show = book.lift<1 || book.bloom>0.001
        guidance.object.isEnabled=show
        guard show, clock<=prior || clock-prior>1/58 else { return }
        prior=clock
        let t:Float = reduced ? 0:clock
        let arrival=book.lift>=1
        let strength:Float=arrival ? book.bloom:1
        let radius:Float=arrival ? 0.72+0.19*strength:1.042
        let spin=t*1.52
        // Broken strands, moving in opposite directions, remain in the stone's
        // own three-dimensional neighbourhood. The camera never faces a billboard.
        for k in 0..<2 {
            for j in 0..<sectors {
                let u=Float(j)/Float(sectors-1)
                let phi:Float=Float(k)*3.14 + u*2.80 + spin
                let mag=radius+0.038*cos(5*phi+spin)
                let p=pose.p + XYZ(mag*cos(phi),0.280+0.253*cos(2*phi+spin),mag*sin(phi))
                let w:Float = strength*(0.004+0.034*sin(u*Float.pi))
                let h=XYZ(0.42*cos(phi),0.84,0.42*sin(phi))*w
                let k0=(k*sectors+j)*2
                points.vertices[k0]=Vertex(p-h)
                points.vertices[k0+1]=Vertex(p+h)
            }
        }
        for j in 0..<flecks {
            let v=Float(j)*0.61803399+t*0.443
            let u=v-floor(v)
            let a:Float=t+Float(j)*2.4
            let r:Float=(0.028+0.017*cos(a*3))*sin(u*Float.pi)*strength
            var p=pose.p+XYZ(cos(a)*(0.90-0.22*u),u*1.53-0.31,sin(a)*(0.90-0.22*u))
            if j%3==0 && !arrival && !reduced {
                p=path.raised(book.lift+(1-book.lift)*u).p + XYZ(0.144*cos(a),0.10,0.825+0.177*sin(a))
            }
            points.bead(sectors*4+6*j,p,r,up,r*2.27,0.4)
        }
        guidance.refresh(points)
    }
}
