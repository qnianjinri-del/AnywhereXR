import Foundation
import RealityKit
import simd

/// A selectable, true-scale inspection plinth. The same 166 assemblies,
/// their pivots and the current grip time are shared with the workshop.
@MainActor final class MotorStudy {
    let stand=Entity()
    private let floor:PitShadows?
    private let floorReceiver=Entity()
    private var shadowMix:Float = -1
    private var previous=Float(-1)
    private let vault=Entity()
    private(set) var isolated=false
    init(in root:Entity,maps:Finishes,folder:URL) async throws {
        stand.addChild(vault)
        stand.name="01 · Technical light"
        stand.isEnabled=false
        root.addChild(stand)
        var carpet=Surface()
        let w:Float=4.8,z:Float=1.14
        carpet.vertices=[Vertex(XYZ(-w,0.004,z+w),0,0),Vertex(XYZ(w,0.004,z+w),1,0),
                         Vertex(XYZ(w,0.004,z-w),1,1),Vertex(XYZ(-w,0.004,z-w),0,1)]
        carpet.quad(0,1,2,3)
        var m=UnlitMaterial(applyPostProcessToneMap:false)
        m.faceCulling = .none
        m.color = .init(tint:.white,texture:try await maps.map("StandSurface"))
        let table=try await Prop(carpet,name:"01 · Rotary table",material:m,radius:10)
        vault.addChild(table.object)
        var curtain=Surface()
        let n=93
        curtain.patch(4,n,closed:false)
        let profile:[(Float,Float)]=[(4.69,-0.23),(4.95,1.86),(4.95,4.31),(0.001,5.18)]
        for (j,ring) in profile.enumerated() {
            let (r,y)=ring
            for index in 0..<n {
                let u=Float(index)/Float(n-1),a=2*Float.pi*u
                curtain.vertices[j*n+index]=Vertex(XYZ(r*sin(a),y,r*cos(a)+z),u,min(0.997,max(0.004,(y+0.20)/5.41)))
            }
        }
        m.color = .init(tint:.white,texture:try await maps.map("BackdropDusk"))
        let wrap=try await Prop(curtain,name:"01 · Cyclorama",material:m,radius:10)
        vault.addChild(wrap.object)
        stand.addChild(floorReceiver)
        floor=try await PitShadows.prepare(folder,in:floorReceiver,bench:true)
    }
    func update(_ active:Bool,phase:Float,section:Float) {
        if isolated != active {
            isolated=active;stand.isEnabled=active;previous = -1
        }
        if !active {return}
        // Expand the cyclorama with the car. Only the floor receivers
        // crossfade. Avoid forcing every garage mesh and print into a
        // transparent render pass when the chassis comes back.
        let bigger=smooth(0.175,0.531,phase)
        let f=1+1.31*bigger
        if previous != f {
            vault.scale=XYZ(f,1+0.61*bigger,f)
            vault.position=XYZ(0,-0.0022*bigger,1.14*(1-bigger-f))
            previous=f
        }
        let show=(1-smooth(0.19,0.79,section))*(1-smooth(0.437,0.762,phase))
        if shadowMix != show {
            shadowMix=show
            floorReceiver.isEnabled=show>0.006
            if show>0.994 || show<=0.006 {floorReceiver.components.remove(OpacityComponent.self)}
            else {floorReceiver.components.set(OpacityComponent(opacity:show))}
        }
        if show>0.006 {floor?.display(min(20,max(0,phase*20/0.86)))}
    }
}
