import Foundation
import RealityKit
import simd
import UIKit

/// The wearer and shield are separate rigid frames. The arc rotates on
/// a transverse hinge. A seal, a frame and a detent remain visible through it.
@MainActor final class HelmetKit {
    private let mount=Entity(),hinge=Entity(),lining=Entity()
    private let helmet=Entity(),lock=Entity(),trackLid=Entity()
    private let collar=Entity()
    private let original:[ModelEntity]
    private var prior:Float = -1
    private var lastLock=false
    private var glass:ModelEntity?
    private let transverse=XYZ(1,0,0)
    private static func band(_ a:Float,_ b:Float,_ r:Float,half:Float=1.28,offset:Float=0,shape:Float=0.045,slice:Int=0,clear:Bool=false) -> Surface {
        let rows=abs(a-b)>0.20 ? 24:3,steps=clear ? 29:81
        var v=Surface()
        _=v.patch(rows,steps,closed:false)
        for j in 0..<rows {
            for i in 0..<steps {
                let x=Float(i+slice*52)/80, y=Float(j)/Float(rows-1)
                let u=half*(2*x-1)+offset
                let pitch=a+(b-a)*y
                let bend=shape*smooth(0.34,1.184,abs(u))
                let latitude=pitch+(pitch<0 ? bend:-bend)
                let distance=r*cos(latitude)
                // Tuck the lens returns inside the lateral Halo arms.
                let w=1-0.18*smooth(0.44,0.91,abs(u))
                let point=XYZ(sin(u)*distance,r*sin(latitude),-cos(u)*distance)*w
                v.vertices[j*steps+i]=Vertex(point,x,y)
            }
        }
        return v
    }
    private func fittingEdge(_ coatings:Finishes) async throws {
        // The inner opening of the neck roll moves down past the wearer's
        // eyes. Keep the change of vantage inside the opaque, padded region.
        func stripe(_ start:Float,_ end:Float,_ r:Float,key:String,color:UIColor) async throws {
            var mat=UnlitMaterial(applyPostProcessToneMap:false)
            mat.faceCulling = .none
            mat.color = .init(tint:color,texture:try await coatings.map(key))
            var panel=Surface()
            let columns=91
            _=panel.patch(2,columns,closed:false)
            for i in 0..<columns {
                let u=Float(i)/Float(columns-1)
                let a=1.80*(2*u-1)
                let arc=0.057*sin(a)*sin(a)
                for k in 0..<2 {
                    let height=(k==0 ? start:end)-arc
                    panel.vertices[k*columns+i]=Vertex(XYZ(r*sin(a),height,-r*cos(a)),u,Float(k))
                }
            }
            let seam=try await Prop(panel,name:"Helmet neck roll "+key,material:mat,radius:0.71)
            seam.object.components.set(DynamicLightShadowComponent(castsShadow:false))
            collar.addChild(seam.object)
        }
        let yarn=UIColor(red:0.126,green:0.15,blue:0.201,alpha:1)
        let hem=UIColor(red:0.58,green:0.61,blue:0.70,alpha:1)
        try await stripe(-0.333,0.346,0.232,key:"Nap",color:yarn)
        try await stripe(-0.353,-0.331,0.231,key:"Brow",color:hem)
        try await stripe(0.343,0.374,0.231,key:"Brow",color:hem)
        mount.addChild(collar)
        collar.isEnabled=false
    }
    init(in room:Entity,source:[ModelEntity],coatings:Finishes) async throws {
        original=source
        mount.name="Helmet · eye box"
        hinge.name="Helmet · hinge"
        room.addChild(mount)
        mount.addChild(hinge);mount.addChild(lining)
        mount.addChild(helmet);mount.addChild(lock)
        try await fittingEdge(coatings)
        for shape in source {
            let item=shape.clone(recursive:true)
            item.position = .zero
            item.name="Flight "+shape.name
            helmet.addChild(item)
            trackLid.addChild(item.clone(recursive:true))
            if shape.name=="Shield1" {
                // Shelf and seated driver use a sealed visor. The one passed
                // to the visitor is unlatched, raised about the two real pins.
                glass=item
            }
        }
        trackLid.name="01 · Track helmet"
        trackLid.position=XYZ(0,0.764,0.040)
        trackLid.orientation=simd_quatf(angle:-0.5*Float.pi,axis:up)
        trackLid.isEnabled=false
        room.addChild(trackLid)
        func add(_ layer:Entity,_ start:Float,_ end:Float,_ distance:Float,_ key:String,
                 _ tint:UIColor = .white,_ alpha:Float=1,_ arc:Float=1.28,_ angle:Float=0,_ seam:Float=0.045) async throws {
            var mat=UnlitMaterial(applyPostProcessToneMap:false)
            mat.faceCulling = .none
            if !key.isEmpty {
                mat.color = .init(tint:tint,texture:try await coatings.map(key))
            } else {mat.color = .init(tint:tint)}
            if alpha<1 || layer===hinge {
                // All moving elements of a lens share a transparent pass.
                // In particular the moving rim must never be used as a
                // full-screen occluder for the next frame.
                mat.blending = .transparent(opacity:.init(floatLiteral:min(alpha,0.998)))
                mat.writesDepth=false
                mat.readsDepth=true
            }
            // Translucent coating on the lateral curves. The central
            // aperture is optically clear from brow to lower gasket.
            let clear=key=="OpticGlass"
            for piece in 0..<(clear ? 2:1) {
                let ribbon=Self.band(start,end,distance,half:arc,offset:angle,shape:seam,slice:piece,clear:clear)
                let part=try await Prop(ribbon,name:"Helmet "+key,material:mat,radius:0.63)
                part.object.components.set(DynamicLightShadowComponent(castsShadow:false))
                layer.addChild(part.object)
            }
        }
        // The central film is optically clear. Its edge profile follows the
        // hinge across the full visual field, including an actual lower gasket.
        let dark=UIColor(red:0.016,green:0.022,blue:0.04,alpha:1)
        try await add(hinge,-0.483,0.614,0.345,"OpticGlass",.white,0.912,1.24)
        try await add(hinge,-0.537,-0.461,0.342,"RubberRim")
        try await add(hinge,-0.465,-0.458,0.342,"",UIColor(red:0.73,green:0.91,blue:1,alpha:1),0.746)
        try await add(hinge,0.463,0.548,0.341,"Brow")
        try await add(hinge,0.547,0.625,0.342,"",dark)
        try await add(lining,0.536,1.011,0.307,"",dark)
        try await add(lining,0.489,0.579,0.303,"Brow")
        try await add(lining,-0.95,-0.527,0.299,"",dark)
        try await add(lining,-0.567,-0.496,0.297,"Brow",.white)
        try await add(lining,-0.62,-0.528,0.293,"RubberRim")
        for j:Float in [-1,1] {
            try await add(lining,-0.664,0.684,0.287,"Brow",.white,1,0.215,j*1.086,0)
            try await add(lining,-0.693,0.691,0.286,"RubberRim",.white,1,0.042,j*0.877,0)
            try await add(hinge,-0.545,-0.431,0.334,"",dark,1,0.069,j*0.531,0.052)
            try await add(hinge,-0.488,-0.449,0.333,"",.darkGray,1,0.041,j*0.531,0.052)
            try await add(lock,-0.471,-0.458,0.321,"",UIColor(red:0.44,green:1,blue:0.817,alpha:1),1,0.031,j*0.531,0.052)
        }
        mount.isEnabled=false
    }
    func preflight(in primer:Entity) {
        // Exercise both sides of all lens pipelines before the wearer enters.
        // Geometry and maps are shared. The sample fits inside the emitter.
        let optics=Entity()
        optics.scale=XYZ(repeating:0.008)
        for branch in [lining,hinge,lock,collar] {
            let node=branch.clone(recursive:true)
            node.isEnabled=true
            optics.addChild(node)
        }
        primer.addChild(optics)
    }
    func update(_ s:PitRun,active:Bool,chase:Bool,room:Entity?,head:simd_float4x4?,reduced:Bool) {
        if trackLid.isEnabled != chase {trackLid.isEnabled=chase}
        if chase {
            let gaze:Float=reduced ? 0:max(-0.23,min(0.23,s.steer*0.087))
            let bank=simd_quatf(angle:gaze*0.37,axis:XYZ(0,0,1))
            let forward=simd_quatf(angle:gaze-0.5*Float.pi,axis:up)
            trackLid.orientation=bank*forward
            trackLid.position=PitView.cockpit.eye+XYZ(-0.053*gaze,-0.009,0.004-0.009*s.drive.brake)
        }
        for part in original where part.isEnabled == (active || chase) {
            part.isEnabled = !(active || chase)
        }
        guard let room,let head,active else {
            if mount.isEnabled {mount.isEnabled=false}
            prior = -1;lastLock=false;return
        }
        if !mount.isEnabled {
            mount.isEnabled=true
        }
        let base=room.orientation.inverse
        mount.position=base.act(head.point-room.position)
        mount.orientation=base*simd_quatf(head)
        let fit=s.fitting,t=fit.t
        let handOff = !reduced && fit.visible
        if helmet.isEnabled != handOff {helmet.isEnabled=handOff}
        if handOff {
            glass?.orientation=fit.shield
            glass?.position=fit.pin-fit.shield.act(fit.pin)
            helmet.position=fit.position
            helmet.orientation=fit.orientation
            helmet.components.set(OpacityComponent(opacity:fit.opacity))
        }
        let drawing = !reduced && t>0.618 && t<0.865
        if collar.isEnabled != drawing {collar.isEnabled=drawing}
        if drawing {
            collar.position.y=0.87-1.74*smooth(0.618,0.865,t)
        }
        let transition:Float = reduced ? 1:max(smooth(0.694,0.779,t),smooth(0.06,0.25,s.visor))
        if transition != prior {
            if transition>0.997 {lining.components.remove(OpacityComponent.self)}
            else {lining.components.set(OpacityComponent(opacity:transition))}
            lining.isEnabled=transition>0.003
            prior=transition
        }
        let down=s.visor
        // The glass is present from the moment the driver sits down.
        // At rest, its trailing edge parks above the visible aperture.
        let arc=0.78*smooth(0,1,down)+0.22*down
        let detent=s.step == .ignition && !reduced ? 0.027*exp(-29*s.fireTime)*sin(57*s.fireTime) : 0
        hinge.orientation=simd_quatf(angle:1.178*(1-arc)-detent,axis:transverse)
        let closed=s.step == .ignition
        if lastLock != closed || lock.isEnabled != closed {lock.isEnabled=closed;lastLock=closed}
    }
}
