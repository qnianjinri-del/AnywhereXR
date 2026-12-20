import Foundation
import RealityKit
import simd

/// Fixed car instruments and a separate lens display, both driven by the precise
/// same transmission, marker and braking state. The route is the mesh source.
@MainActor final class RacePanel {
    private let panel:Prop,film:Prop,deck=Entity()
    private var wheel=InstrumentFace(wheel:true),visor=InstrumentFace(wheel:false)
    private let mini:[SIMD2<Float>]
    private var last:Double = -50
    private var previous: PitRun.Step?
    static func project(_ p:XYZ)->SIMD2<Float> {SIMD2(p.x*0.111,(p.z+321)*0.108)}
    init(room:Entity,yoke:Entity,route:RacingCircuit,finishes:Finishes) async throws {
        let origin=Entity()
        let tilt=simd_quatf(angle:-0.294,axis:XYZ(1,0,0))
        origin.position=tilt.act(XYZ(0,0.046,0.03236))
        origin.orientation=tilt
        yoke.addChild(origin)
        let lcd=Entity()
        origin.addChild(lcd)
        var bg=UnlitMaterial(applyPostProcessToneMap:false)
        bg.color = .init(tint:.white,texture:try await finishes.map("RaceLCD"))
        let back=ModelEntity(mesh:.generatePlane(width:0.101,height:0.0531),materials:[bg])
        lcd.addChild(back)
        var mat=UnlitMaterial(applyPostProcessToneMap:false)
        mat.color = .init(tint:.white,texture:try await finishes.map("Segment"))
        mat.blending = .transparent(opacity:.init(floatLiteral:1))
        mat.faceCulling = .none;mat.writesDepth=false
        mini=(0...156).map {Self.project(route.course.at(Float($0)/156*route.course.length).p)}
        let initial=PitRun()
        wheel.wheel(initial)
        panel=try await Prop(wheel.surface,name:"01 · Control",material:mat,radius:0.18)
        lcd.addChild(panel.object)
        mat.blending = .transparent(opacity:.init(floatLiteral:0.936))
        visor.visor(initial,path:mini,origin:Self.project(.zero))
        film=try await Prop(visor.surface,name:"01 · Visor",material:mat,radius:0.93)
        film.object.components.set(DynamicLightShadowComponent(castsShadow:false))
        deck.addChild(film.object)
        room.addChild(deck);deck.isEnabled=false
    }
    func show(_ s:PitRun,now:Double,inside:Bool,room:Entity?,head:simd_float4x4?) {
        let lit=inside && s.step == .ignition && s.fireTime>=0.371 && head != nil
        if lit,let room,let head {
            let q=room.orientation.inverse
            deck.position=q.act(head.point-room.position)
            deck.orientation=q*simd_quatf(head)
        }
        let change=deck.isEnabled != lit
        if change {deck.isEnabled=lit}
        guard change || previous != s.step || now<last || (inside && now-last>1.0/42.0) else {return}
        last=now;previous=s.step
        wheel.wheel(s);panel.refresh(wheel.surface)
        if lit {
            visor.visor(s,path:mini,origin:Self.project(s.drive.at.p))
            film.refresh(visor.surface)
        }
    }
}
