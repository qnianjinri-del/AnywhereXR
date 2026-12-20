import Foundation
import UIKit
import RealityKit
import simd
import QuartzCore

@MainActor final class OrbitalLibrary {
    private let library:Finishes
    private var palette:[String:any Material]=[:]
    init(_ url:URL) {library=Finishes(url)}
    func probe(_ name:String) async throws ->EnvironmentResource {try await library.environment(name)}
    func field(_ name:String,_ light:Entity,_ gain:Float) async throws {
        let exposure=try await library.environment(name)
        var field=ImageBasedLightComponent(source:.single(exposure),intensityExponent:gain)
        field.inheritsRotation=true
        light.components.set(field)
    }
    private func second(_ name:String,_ raw:Bool=false) async throws -> MaterialParameters.Texture {
        var t=try await library.map(name,data:raw)
        t.uvIndex=1
        return t
    }
    func prepare(_ rows:[PitArchive.Paint]) async throws {
        let shade=try await second("Occlusion",true)
        for p in rows {
            try Task.checkCancellation()
            let color=UIColor(red:CGFloat(p.color[0]),green:CGFloat(p.color[1]),blue:CGFloat(p.color[2]),alpha:1)
            let albedo:MaterialParameters.Texture?=p.map.isEmpty ? nil:try await library.map(p.map)
            if p.light>=0.42 {
                var m=UnlitMaterial(applyPostProcessToneMap:false)
                m.color = .init(tint:color,texture:albedo)
                palette[p.name]=m
                continue
            }
            var m=PhysicallyBasedMaterial()
            m.baseColor = .init(tint:color,texture:albedo)
            if p.map=="Anodized" {
                m.roughness = .init(texture:try await library.map("Matte",data:true))
                m.metallic = .init(texture:try await library.map("Conduct",data:true))
            }else{
                m.metallic = .init(floatLiteral:p.metal)
                m.roughness = .init(floatLiteral:p.rough)
                if ["Graft","Milled","Foil"].contains(p.map) {
                    m.roughness = .init(scale:1,texture:try await library.map(p.map+"Gloss",data:true))
                    m.normal = .init(texture:try await library.map(p.map+"Normal"))
                }
            }
            m.specular=0.37
            if p.coat>0.01 {
                m.clearcoat = .init(floatLiteral:p.coat)
                m.clearcoatRoughness=0.19
            }
            if p.name.hasPrefix("GI"),let sep=p.name.firstIndex(of:"_") {
                let name=String(p.name[..<sep].dropFirst(2))
                let indirect=try await second("Bounce"+name)
                m.emissiveColor = .init(texture:indirect)
                m.emissiveIntensity=name=="KiteBody" ? 0.484:name=="Helm" ? 0.98:1.11
            } else {
                m.ambientOcclusion = .init(texture:shade)
                if p.map=="Lattice" {
                    m.emissiveColor = .init(texture:albedo)
                    m.emissiveIntensity=0.43
                }else if p.light>0 {
                    m.emissiveColor = .init(texture:albedo)
                    m.emissiveIntensity=p.map=="TrackID" ? 0.35:p.light
                }
            }
            palette[p.name]=m
        }
    }
    func surface(_ name:String) async throws -> MaterialParameters.Texture {try await library.map(name)}
    func relief() async throws -> MaterialParameters.Texture {try await library.map("Slope",data:true)}
    func lightMap() async throws -> MaterialParameters.Texture {try await library.map("Photons")}
    func parts(_ s:PitArchive.Block) throws -> [any Material] {
        try s.slots.map { slot -> any Material in
            guard let material=palette[slot.paint] else {throw StageFault.art(slot.paint)}
            return material
        }
    }
}

@MainActor final class OrbitStage {
    struct Link {
        let rig:PartFlight
        let node:ModelEntity
        var axis:XYZ {let a=rig.axis;return unit(XYZ(a[0],a[1],a[2]))}
    }
    private let bay=Entity(), space=Entity(), berth=Entity()
    @MainActor private final class Terminator {
        private let receiver:Entity
        private let daylight:EnvironmentResource
        private let darkness:EnvironmentResource
        private let dayEV:Float
        private let nightEV:Float
        private var painted:Float = -100
        init(_ lamp:Entity,_ day:EnvironmentResource,_ night:EnvironmentResource,
             _ dayEV:Float,_ nightEV:Float) {
            receiver=lamp;daylight=day;darkness=night
            self.dayEV=dayEV;self.nightEV=nightEV
            expose(0)
        }
        func expose(_ sun:Float) {
            let v=smooth(-0.476,0.053,sun)
            if abs(painted-v)<0.008 && !(v==0 || v==1) {return}
            if painted==v {return}
            painted=v
            // Use a single material path over the whole day-night cycle.
            var image=ImageBasedLightComponent(source:.blend(darkness,daylight,v),
                       intensityExponent:nightEV+(dayEV-nightEV)*v)
            image.inheritsRotation=true
            receiver.components.set(image)
        }
    }
    private var environment=[Terminator]()
    private let solar=DirectionalLight()
    private let room=Entity()
    private var objects=[Link]()
    private var buffers=[LowLevelMesh]()
    private var sky:Firmament?
    private var orb:Prop?
    private var regolith:ShaderGraphMaterial?
    private var incidence=XYZ(repeating:-10)
    private var blue=XYZ(repeating:-10)
    #if DEBUG && targetEnvironment(simulator)
    private(set) var shaderStatus="baked"
    #endif
    private func reliefSurface(_ metal:OrbitalLibrary) async throws -> any Material {
        if #available(visionOS 27.0,*) {
            do {
                let lit=try await Lunation.make(metal.surface("Halo"),metal.relief())
                self.regolith=lit
                #if DEBUG && targetEnvironment(simulator)
                shaderStatus="LRO"
                #endif
                return lit
            }catch is CancellationError {throw CancellationError()}catch {
                #if DEBUG && targetEnvironment(simulator)
                shaderStatus="Moon fallback "+String(describing:error)
                #endif
                try Task.checkCancellation()
            }
        }
        var fixed=UnlitMaterial(applyPostProcessToneMap:false)
        fixed.color = .init(texture:try await metal.surface("Selene"))
        return fixed
    }
    private func illuminate(_ run:ArcFlight,_ model:ModelEntity) {
        guard var ice=regolith else{return}
        let a=run.moon.attitude.inverse
        let day=smooth(-0.51,0.58,run.sun)
        let sun=a.act(unit(XYZ(-0.83,0.31+day*0.34,0.328+day*0.294)))
        let earth=a.act(unit(XYZ(0.86,-0.51,-0.21-day*0.196)))
        if simd_length_squared(incidence-sun)<0.00000001 && simd_length_squared(earth-blue)<0.00000001 {return}
        do {
            try ice.setParameter(name:"Sun",value:.simd3Float(sun))
            try ice.setParameter(name:"Earth",value:.simd3Float(earth))
            model.model?.materials=[ice]
            regolith=ice;incidence=sun;blue=earth
        }catch {
            #if DEBUG && targetEnvironment(simulator)
            shaderStatus="transport error "+String(describing:error)
            #endif
        }
    }
    private var base:WorkshopBase?
    private let primer=Entity()
    private var samples=[String:(Int,ModelEntity)]()
    func prime(_ wrist:Entity) {
        primer.position=XYZ(0,0.067,0)
        if let light=bay.components[ImageBasedLightComponent.self] {primer.components.set(light)}
        var done=Set<ObjectIdentifier>()
        for (_,part) in samples.values where done.insert(ObjectIdentifier(part)).inserted {
            let proxy=part.clone(recursive:false)
            proxy.position = .zero;proxy.orientation=simd_quatf(angle:0,axis:up)
            proxy.scale=XYZ(repeating:0.00013)
            proxy.components.set(ImageBasedLightReceiverComponent(imageBasedLight:primer))
            proxy.components.set(DynamicLightShadowComponent(castsShadow:false))
            primer.addChild(proxy)
        }
        samples.removeAll()
        wrist.addChild(primer)
    }
    func approach(){base?.willEnter(eye:XYZ(0,0,3.34))}
    func cross(){base?.willEnter(eye:ArcStop.bridge.eye)}
    private var lastSun:Float = -100
    private var lastLever:Float = -100
    private var lastWindow:Float = -100
    private var lastAngle:Float = -100
    private var lastObserver=XYZ.zero
    private let folder=Art.file("Orbit")
    private let interior:Set<String>=["Cabin","Helm","Surround","Shutter"]
    private func install(_ pack:PitArchive,_ uv:Data,_ metal:OrbitalLibrary,report:(Double)->Void) async throws {
        guard uv.count==pack.exposure.count*8 else {throw StageFault.art("ARC · UV")}
        for (i,s) in pack.spec.surfaces.enumerated() {
            try Task.checkCancellation()
            let g=pack.spec.groups[i]
            var attrs:[LowLevelMesh.Attribute]=[
                .init(semantic:.position,format:.float3,offset:0),
                .init(semantic:.normal,format:.float3,offset:12),
                .init(semantic:.uv0,format:.float2,offset:24)
            ]
            var layout:[LowLevelMesh.Layout]=[.init(bufferIndex:0,bufferStride:32)]
            if s.basisAt != nil {
                attrs.append(.init(semantic:.tangent,format:.float3,layoutIndex:1,offset:0))
                attrs.append(.init(semantic:.bitangent,format:.float3,layoutIndex:1,offset:12))
                layout.append(.init(bufferIndex:1,bufferStride:24))
            }
            let skylight=layout.count
            attrs.append(.init(semantic:.uv1,format:.float2,layoutIndex:skylight,offset:0))
            layout.append(.init(bufferIndex:skylight,bufferStride:8))
            let mesh=try LowLevelMesh(descriptor:.init(vertexCapacity:s.vertices,vertexAttributes:attrs,
                     vertexLayouts:layout,indexCapacity:s.elements,indexType:.uint32))
            mesh.withUnsafeMutableBytes(bufferIndex:skylight) { dst in
                let start=s.exposureAt*8,end=start+s.vertices*8
                uv.withUnsafeBytes { (tex:UnsafeRawBufferPointer) in
                    dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:tex[start..<end]))
                }
            }
            if let offset=s.basisAt {
                pack.basis.withUnsafeBytes { store in
                    mesh.withUnsafeMutableBytes(bufferIndex:1) { dst in
                        dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:store[offset..<(offset+s.vertices*24)]))
                    }
                }
            }
            pack.data.withUnsafeBytes { bytes in
                mesh.withUnsafeMutableBytes(bufferIndex:0) { dst in
                    dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:bytes[s.at..<s.vEnd]))
                }
                mesh.withUnsafeMutableIndices { dst in
                    dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:bytes[s.vEnd..<s.limit]))
                }
            }
            let slop=XYZ(repeating:0.004)
            let bounds=BoundingBox(min:s.minimum-slop,max:s.maximum+slop)
            mesh.parts.replaceAll(s.slots.enumerated().map { (j,k) in
                LowLevelMesh.Part(indexOffset:k.offset*MemoryLayout<UInt32>.stride,indexCount:k.count,materialIndex:j,bounds:bounds)
            })
            buffers.append(mesh)
            let parts=try metal.parts(s)
            let obj=ModelEntity(mesh:try await MeshResource(from:mesh),materials:parts)
            obj.name=g.name
            let inBay=interior.contains(String(g.family.prefix(while:{$0 != ":"})))
            let localLight=g.family.hasPrefix("KiteBody:") || g.family.hasPrefix("DryDock:")
            obj.components.set(ImageBasedLightReceiverComponent(imageBasedLight:inBay ? bay:localLight ? berth:space))
            obj.position=g.origin
            room.addChild(obj)
            if inBay {
                base?.finish(obj)
                for (j,slot) in s.slots.enumerated() where parts[j] is PhysicallyBasedMaterial {
                    let id=slot.paint+(s.basisAt==nil ? "Uv":"Tn")
                    if (samples[id]?.0 ?? Int.max)>s.elements {samples[id]=(s.elements,obj)}
                }
            }
            objects.append(Link(rig:g,node:obj))
            report(0.33+0.365*Double(i+1)/Double(pack.spec.surfaces.count))
            if i%3==0 {await Task.yield()}
        }
    }
    private var lightSheet=ArcLight()
    private var relay:Prop?
    private var glowFrame:Double = -100
    let sound=ArcSound()
    private let kite=Entity()
    private var mobile=[Link]()
    private var brakes:Float = -1
    private func prepareVessel() {
        kite.name="KITE 03 · 远航"
        room.addChild(kite)
        for item in objects {
            let rig=item.rig
            if rig.family.hasPrefix("KiteBody:") {
                kite.addChild(item.node)
                item.node.position=rig.origin-ArcFlight.datum
                mobile.append(item)
            }else if rig.family.hasPrefix("DryDock:") && rig.name != "Berth" {
                mobile.append(item)
            }
        }
        brakes = -1
    }
    private func rendezvous(_ run:ArcFlight,_ reduced:Bool) {
        let range=max(0,-run.eye.z)
        let show=range>2.44 || run.dock>0 || run.cruise>0.04
        if kite.isEnabled != show {kite.isEnabled=show}
        let lift=run.berthRise
        if !show && brakes==lift {return}
        brakes=lift
        let (position,rotation)=run.shipPose(reduced:reduced)
        kite.position=position;kite.orientation=rotation

        for item in mobile {
            let rig=item.rig,obj=item.node
            switch rig.name {
            case "KiteL","KiteR":
                let start:Float=rig.name=="KiteR" ? 0:0.076
                let yaw:Float=1-smooth(start,0.902+start,run.unfold)
                let sweep:Float=1-smooth(0.354+start,0.923+start,run.unfold)
                obj.orientation=simd_quatf(angle:yaw*1.416,axis:item.axis)*simd_quatf(angle:sweep*0.736,axis:XYZ(1,0,0))
            case "NozzleL","NozzleR":
                obj.orientation=simd_quatf(angle:run.motor,axis:item.axis)
            case "Reticle","Guided":
                if obj.isEnabled {obj.isEnabled=false}
            case "Elevator":
                obj.position=rig.origin+up*lift
            default:
                if rig.name.hasPrefix("Talon") {
                    let r=1-smooth(0.865,0.998,run.dock)
                    obj.position=rig.origin+up*lift
                    obj.orientation=simd_quatf(angle:r*1.582,axis:item.axis)
                }
            }
        }
    }

    func load(into courtyard:Entity,report:(Double)->Void) async throws {
        let url=folder
        let (pack,second)=try await Task.detached(priority:.userInitiated) {
            let data=try PitArchive(url)
            let uv=try Data(contentsOf:url.appendingPathComponent("Second.bin"),options:.mappedIfSafe)
            return (data,uv)
        }.value
        report(0.07)
        let metal=OrbitalLibrary(url)
        room.name="ARC 07 · Meridian"
        courtyard.addChild(room)
        room.addChild(bay);room.addChild(space);room.addChild(berth)
        try await metal.field("PortIBL",bay,-0.69)
        report(0.156)
        let onset=try await metal.probe("OuterProbe")
        let eclipse=try await metal.probe("Nocturne")
        environment.append(Terminator(space,onset,eclipse,0.15,-0.48))
        report(0.181)
        let arrival=try await metal.probe("BerthIBL")
        let dusk=try await metal.probe("BlueDock")
        environment.append(Terminator(berth,arrival,dusk,-0.12,-0.34))
        report(0.219)
        try await metal.prepare(pack.spec.palette)
        report(0.33)
        solar.light.intensity=0.1
        solar.light.color=UIColor(red:1,green:0.902,blue:0.76,alpha:1)
        solar.orientation=simd_quatf(from:XYZ(0,0,-1),to:unit(XYZ(0.48,-0.448,0.761)))
        var sh=DirectionalLightComponent.Shadow(shadowProjection:.automatic(maximumDistance:121),depthBias:0.28,cullMode:nil)
        if #available(visionOS 27.0,*) {sh.cascades = .fixed(3,bias:0.23)}
        solar.shadow=sh
        room.addChild(solar)
        base=WorkshopBase(room)
        try await install(pack,second,metal,report:report)
        prepareVessel()
        let moonMesh=try await Task.detached(priority:.userInitiated) {
            let result=try ArchiveMesh(url:url.appendingPathComponent("Moon.wr3d")).unpack()
            guard result.valid() else{throw StageFault.art("LRO")}
            return result
        }.value
        let moonGlass=try await reliefSurface(metal)
        let model=try await Prop(moonMesh,name:"LRO · Selene",material:moonGlass,radius:1.03)
        model.object.isEnabled=false
        model.object.components.set(DynamicLightShadowComponent(castsShadow:false))
        room.addChild(model.object)
        orb=model
        var particles=UnlitMaterial(applyPostProcessToneMap:false)
        particles.blending = .transparent(opacity:.init(floatLiteral:0.872))
        particles.color = .init(texture:try await metal.lightMap())
        particles.faceCulling = .none
        particles.writesDepth=false
        let layer=try await Prop(lightSheet.sheet,name:"Photons · Relay",material:particles,radius:161)
        layer.object.components.set(DynamicLightShadowComponent(castsShadow:false))
        relay=layer
        room.addChild(layer.object)
        let firmament=try await Firmament(url)
        sky=firmament
        room.addChild(firmament.frame)
        try await sound.load(room)
        report(0.795)
        reset()
    }
    func reset() {
        sound.reset()
        base?.stop()
        glowFrame = -100
        lastWindow = -100;lastLever = -100;lastSun = -100;lastAngle = -100
        animate(ArcFlight(),clock:CACurrentMediaTime(),reduced:false)
    }
    func animate(_ run:ArcFlight,clock:Double,reduced:Bool) {
        if abs(run.sun-lastSun)>0.003 {
            lastSun=run.sun
            for field in environment {field.expose(run.sun)}
            solar.light.intensity=34+9720*smooth(-0.191,0.13,run.sun)
        }
        let iris=lastWindow != run.window
        let retract=iris || lastLever != run.lever
        let spinning=lastAngle != run.roll
        if iris || retract || spinning {
            for item in objects {
                let g=item.rig, obj=item.node
                if g.lane=="shutter" {
                    if iris { (obj.position,obj.orientation)=g.pose(1-run.window) }
                } else if g.name=="Meridian" || g.name=="Secondary" {
                    if spinning {
                        let angle:Float=g.name=="Meridian" ? run.roll : -run.roll*0.717
                        obj.orientation=simd_quatf(angle:angle,axis:item.axis)
                    }
                } else if retract && ["Turntable","Coupling","Plinth"].contains(g.name) {
                    obj.position=g.origin-up*(1.65*smooth(0,1,run.lever))
                    if g.name != "Plinth" {
                        let angle:Float=g.name=="Turntable" ? -run.window*1.49:run.window*2.55
                        obj.orientation=simd_quatf(angle:angle,axis:item.axis)
                    }
                    obj.isEnabled=run.lever<0.999
                }
            }
            lastWindow=run.window;lastLever=run.lever;lastAngle=run.roll
        }
        if let model=orb?.object {
            if model.isEnabled != run.moon.visible {model.isEnabled=run.moon.visible}
            if run.moon.visible {
                model.position=run.eye+run.moon.center
                model.orientation=run.moon.attitude
                illuminate(run,model)
                model.scale=XYZ(repeating:max(0.00008,run.moon.radius))
            }
        }
        sound.tick(run)
        rendezvous(run,reduced)
        base?.update(clock:clock,eye:run.eye,view:.arrival)
        if clock-glowFrame>0.017 || run.moon.visible || run.moving || iris || run.aiming {
            glowFrame=clock
            lightSheet.frame(run,observer:run.eye,reduced:reduced)
            if let relay {
                relay.object.isEnabled=lightSheet.used>0
                if lightSheet.used>0 {relay.refresh(lightSheet.sheet)}
            }
        }
        sky?.tick(run.sun,eye:run.eye,age:run.seconds,reduced:reduced,now:clock)
    }
}
