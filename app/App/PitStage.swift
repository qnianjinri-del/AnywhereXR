import Foundation
import UIKit
import Metal
import RealityKit
import simd
import QuartzCore

@MainActor final class Finishes {
    private var library: [String:TextureResource]=[:]
    private(set) var paint: [String:any Material]=[:]
    private var root: URL
    private let livery: BadgeRaster?
    private let tiled: MaterialParameters.Texture.Sampler
    #if DEBUG && targetEnvironment(simulator)
    private(set) var blocks=0
    #endif
    init(_ directory:URL) {
        root=directory
        livery = BadgeVault.layer(in:directory)
        let descriptor=MTLSamplerDescriptor()
        descriptor.sAddressMode = .repeat
        descriptor.tAddressMode = .repeat
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        descriptor.maxAnisotropy=8
        tiled = .init(descriptor)
    }
    func map(_ name:String, data:Bool=false) async throws -> MaterialParameters.Texture {
        if let t=library[name] { return .init(t,sampler:tiled) }
        if !data, let livery, livery.spots[name] != nil {
            let dir = root
            let pixels = try await Task.detached(priority:.userInitiated) {
                try autoreleasepool {try livery.overlay(name,folder:dir)}
            }.value
            try Task.checkCancellation()
            let art = try await TextureResource(image:pixels,options:.init(semantic:.color))
            library[name]=art
            return .init(art,sampler:tiled)
        }
        let ktx=root.appendingPathComponent(name+".ktx")
        if !data && FileManager.default.fileExists(atPath:ktx.path),
           let art=try? await MipChain.load(ktx) {
            library[name]=art
            #if DEBUG && targetEnvironment(simulator)
            blocks+=1
            #endif
            return .init(art,sampler:tiled)
        }
        let jpg=root.appendingPathComponent(name+".jpg")
        let url=FileManager.default.fileExists(atPath:jpg.path) ? jpg:root.appendingPathComponent(name+".png")
        let art=try await TextureResource(contentsOf:url,options:.init(semantic:name.hasSuffix("Normal") ? .normal : data ? .raw : .color))
        library[name]=art
        return .init(art,sampler:tiled)
    }
    private static let relief: Set<String>=["Weave","Brake","Tread","Brush","Braid","Nap","Epoxy","Circuit","Kerbing","Grass","FastLane","PitApron","Divider","Trench","Moraine"]
    private func loadMap(_ key:String) async throws {
        let raw=key.hasSuffix("Gloss") || ["Rough","Clear","Metal","Cavity"].contains(key)
        _=try await map(key,data:raw)
    }
    func prime(_ palette: [PitArchive.Paint], report:(Double)->Void) async throws {
        var todo=Set(palette.map(\.map).filter{!$0.isEmpty})
        for prefix in Self.relief.intersection(todo) {
            todo.insert(prefix+"Normal");todo.insert(prefix+"Gloss")
        }
        todo.formUnion(["Rough","Metal","Clear","Cavity"])
        // Bound the number of full-size decode buffers in flight.
        let keys=todo.sorted()
        for i in stride(from:0,to:keys.count,by:2) {
            try Task.checkCancellation()
            async let first:Void=loadMap(keys[i])
            if i+1 < keys.count {try await loadMap(keys[i+1])}
            try await first
            if i%6 == 0 {report(0.048+0.126*Double(i+1)/Double(keys.count))}
        }
        let bytes=try await TextureResource(contentsOf:root.appendingPathComponent("Exposure.png"),options:.init(semantic:.raw))
        let sample=MTLSamplerDescriptor()
        sample.sAddressMode = .clampToEdge;sample.tAddressMode = .clampToEdge
        sample.mipFilter = .notMipmapped;sample.magFilter = .linear;sample.minFilter = .linear
        var shade=MaterialParameters.Texture(bytes,sampler:.init(sample))
        shade.uvIndex=1
        for p in palette {
            let color=UIColor(red:CGFloat(p.color[0]),green:CGFloat(p.color[1]),blue:CGFloat(p.color[2]),alpha:1)
            let tex:MaterialParameters.Texture?=p.map.isEmpty ? nil:try await map(p.map)
            // Emissive fixture faces, environment and pre-lit surface charts.
            let flat=p.map=="Altitude" || p.map.hasPrefix("Bake") || p.map.hasPrefix("Display") ||
                     p.map=="Standby" || p.light>=0.70
            if flat || ["BoxShade","ShadowLine","BurnLine"].contains(p.map) {
                var m=UnlitMaterial(applyPostProcessToneMap:false)
                m.color = .init(tint:color,texture:tex)
                if !flat {
                    m.blending = .transparent(opacity:.init(floatLiteral:0.64))
                    m.writesDepth=false
                }
                if p.map=="Altitude" {m.faceCulling = .none}
                paint[p.name]=m
                continue
            }
            var m=PhysicallyBasedMaterial()
            m.baseColor = .init(tint:color,texture:tex)
            if p.name=="Enamel" {
                m.roughness = .init(texture:try await map("Rough",data:true))
                m.metallic = .init(texture:try await map("Metal",data:true))
                m.clearcoat = .init(texture:try await map("Clear",data:true))
                m.clearcoatRoughness=0.178
                m.specular=0.37
                m.ambientOcclusion = .init(texture:try await map("Cavity",data:true))
            } else {
                m.roughness = .init(floatLiteral:p.rough)
                m.metallic = .init(floatLiteral:p.metal)
                m.specular=0.34
                m.ambientOcclusion = .init(texture:shade)
                if p.coat>0 {
                    m.clearcoat = .init(floatLiteral:p.coat)
                    m.clearcoatRoughness=0.21
                }
            }
            if Self.relief.contains(p.map) {
                m.normal = .init(texture:try await map(p.map+"Normal"))
                m.roughness = .init(scale:p.map=="Weave" ? 1.18:1,texture:try await map(p.map+"Gloss",data:true))
            }
            if ["Nap","Tread","WallRubber","WallRear"].contains(p.map) {m.specular=0.215}
            if p.map=="Weave" {m.metallic=0.197;m.specular=0.208}
            if p.map=="Epoxy" {
                m.specular=0.62;m.metallic=0.048
                m.clearcoat=0.204;m.clearcoatRoughness=0.212
                m.blending = .transparent(opacity:.init(floatLiteral:0.127))
                m.writesDepth=false
            }
            // Most of the illuminated rear panels have their own static GI.
            // Ink on smaller equipment is matte. Retain highlights on the
            // steel bezels but avoid a uniform grey wash over the printing.
            let vinyl=["Team","BannerBox","GridOne","UprightTeam","Roller","ApronInk","Warmer"].contains(p.map)
            if vinyl {
                m.metallic=0.018;m.specular=0.093;m.clearcoat=0.009;m.roughness=0.57
            }
            if ["PodL","PodR","ShroudL","ShroudR","TubL","TubR","Sting","Drag","Port","Plank","BladeL","BladeR"].contains(p.map) {
                m.specular=0.215
                m.clearcoat=0.065;m.clearcoatRoughness=0.16
                m.roughness = .init(floatLiteral:max(0.259,p.rough*0.855))
            }
            if p.light>0 && !vinyl {
                m.emissiveColor = .init(color:color,texture:tex)
                m.emissiveIntensity=p.light
            }
            if p.opacity<1 || ["Needles","WireMesh"].contains(p.map) {
                m.blending = .transparent(opacity:.init(floatLiteral:p.opacity))
                m.faceCulling = .none
                if p.opacity==1 {
                    m.opacityThreshold = p.map=="WireMesh" ? 0.19:0.27
                    m.writesDepth = true
                }
            }
            paint[p.name]=m
        }
    }
    func machinery() async throws -> PhysicallyBasedMaterial {
        guard var m=paint["Enamel"] as? PhysicallyBasedMaterial else {throw StageFault.art("Enamel")}
        var base=try await map("ToolMetal")
        var rough=try await map("ToolGloss",data:true)
        base.uvIndex=1;rough.uvIndex=1
        m.baseColor = .init(tint:.white,texture:base)
        m.roughness = .init(texture:rough)
        m.ambientOcclusion = .init(texture:try await map("ToolRelief",data:true))
        return m
    }
    func spinning(_ entries:[PitArchive.Paint]) async throws -> [[String:any Material]] {
        var films=[[String:any Material]]()
        for k in 1...5 {
            var plates=[String:any Material]()
            for p in entries where ["WallRubber","WallRear","Tread"].contains(p.map) {
                guard var m=paint[p.name] as? PhysicallyBasedMaterial else {throw StageFault.art(p.map)}
                let key=p.map+"Roll"+String(k)
                m.baseColor.texture=try await map(key)
                if p.map=="Tread" {
                    m.normal = .init(texture:try await map(key+"Normal"))
                    m.roughness = .init(scale:1,texture:try await map(key+"Gloss",data:true))
                }
                plates[p.name]=m
            }
            films.append(plates)
        }
        return films
    }
    func pigment(in room:Entity) async throws -> ModelEntity {
        var m=UnlitMaterial(applyPostProcessToneMap:false)
        m.color = .init(tint:UIColor(white:0.879,alpha:1),texture:try await map("Resin"))
        // Explicit authored footprint rather than the platform's plane UV convention.
        var floor=Surface()
        floor.vertices=[Vertex(XYZ(-5.6,-0.0015,6.25),0,0),Vertex(XYZ(5.6,-0.0015,6.25),1,0),
                        Vertex(XYZ(5.6,-0.0015,-7.74),1,1),Vertex(XYZ(-5.6,-0.0015,-7.74),0,1)]
        floor.quad(0,1,2,3)
        let plate=try await Prop(floor,name:"Resin",material:m,radius:10)
        room.addChild(plate.object)
        return plate.object
    }
    func environment(_ name:String) async throws -> EnvironmentResource {
        let buf=try Data(contentsOf:root.appendingPathComponent(name+".rgba16"),options:.mappedIfSafe)
        let flags=CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue).union(.floatComponents).union(.byteOrder16Little)
        let width=Int(sqrt(Double(buf.count/4)))
        guard (1024...4096).contains(width),buf.count==width*width*4,
              let pixels=CGDataProvider(data:buf as CFData),
              let profile=CGColorSpace(name:CGColorSpace.extendedLinearSRGB),
              let field=CGImage(width:width,height:width/2,bitsPerComponent:16,bitsPerPixel:64,bytesPerRow:width*8,
                          space:profile,bitmapInfo:flags,provider:pixels,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        else {throw StageFault.art("RB19 · 灯场")}
        return try await EnvironmentResource(equirectangular:field,withName:"Alpenring"+name)
    }
}

@MainActor final class PitStage {
    struct Link {
        let rig:PartFlight
        let node:ModelEntity
    }
    struct Hub {
        let node:ModelEntity
        let front:Bool
        let rolling:Bool
        let inside:Float
        let corner:Int
        let rest:XYZ
    }
    struct Wishbone {
        let node:ModelEntity
        let corner:Int
        let pivot:XYZ
        let travel:Float
        let rest:XYZ
    }
    struct Section {
        let node:ModelEntity
        let center:XYZ
        let reach:Float
    }
    static let motorStems:Set<String>=["Crankset","Heads","Sonic","Hybrid","Shift"]
    static let skinStems:Set<String>=["Wings","Axles","Finish","Under","Cell","Console"]
    private let rig=Entity(), skin=Entity(), train=Entity(), yoke=Entity()
    private let world=Entity(), garage=Entity(), track=Entity(), sun=Entity(), lights=Entity()
    private let daylightKey=DirectionalLight()
    // The two reflection fields are immutable. Travel through the open door
    // in body order rather than rebuilding the full-room probe during a frame.
    private var crossings=[(at:Float,part:ModelEntity)]()
    private var nextCrossing=0
    private var sky:ModelEntity?, pin:ModelEntity?
    #if DEBUG && targetEnvironment(simulator)
    private(set) var importedBlocks=0
    #endif
    private var buffers=[LowLevelMesh]()
    private var movers=[Link](), hubs=[Hub](), sections=[Section]()
    private var rods=[Wishbone]()
    private var slicks=[(node:ModelEntity,levels:[[any Material]])]()
    private var shutterIndex=0
    private var lamps=[ModelEntity?](repeating:nil,count:6)
    private var pilot=[ModelEntity]()
    private var shutter:Link?, steer:PartFlight?,wing:Link?
    private var study:MotorStudy?
    private var magnifier:DetailStage?
    private var closeStudy=false
    private var detailID:DetailGroup?
    private var aperture:Float=0
    private var softbox:PitShadows?
    private var basecoat:WorkshopBase?
    private var mirrors=[MirrorGlass]()
    private var runningBench:CrankBench?
    private var rearField:PitRear?
    private var seals:HelmetKit?
    private var instruments:RacePanel?
    private var lastCount = -1, lastGreen=false
    private var previous:PitRun?
    private var lastLocation=XYZ(repeating:10000)
    private var sfx=PitAudio()
    private var entered=false
    private var station=PitView.arrival
    var standAngle:Float=0
    private var lastTurn:Float=0
    private var displayTurn:Float=0
    private var previousOnboard=false
    private var previousOpacity:Float = -1
    private var shutterLight:Float = 0
    private let primer=Entity()
    func primeAtGrip(_ grip:Entity) {
        primer.position=XYZ(0,0.067,0)
        grip.addChild(primer)
    }
    private let column=XYZ(0,0.289785,0.957093)
    private(set) var circuit:RacingCircuit?
    var sound:Bool=true {didSet {if !sound {sfx.cut()}}}
    func suspend() {sfx.cut()}
    func load(into room:Entity, report:(Double)->Void) async throws {
        let dir=Art.file("Pit")
        let (pack,route)=try await Task.detached(priority:.userInitiated) {
            try (PitArchive(dir),RacingCircuit(dir.appendingPathComponent("Ring.json")))
        }.value
        circuit=route
        try Task.checkCancellation()
        report(0.048)
        let finishes=Finishes(dir)
        try await finishes.prime(pack.spec.palette,report:report)
        let films=try await finishes.spinning(pack.spec.palette)
        let tooling=try await finishes.machinery()
        let machineUV=try Data(contentsOf:dir.appendingPathComponent("ToolUV.bin"),options:[.mappedIfSafe])
        guard pack.spec.surfaces.count>254,pack.spec.surfaces[254].exposureAt*8==machineUV.count else {throw StageFault.art("ToolUV")}
        let toolLight=Entity()
        toolLight.name="01 · Bench strip lights"
        let boothProbe=try await finishes.environment("Toolroom")
        var taskLight=ImageBasedLightComponent(source:.single(boothProbe),intensityExponent:0.04)
        taskLight.inheritsRotation=true
        toolLight.components.set(taskLight)
        room.addChild(toolLight)
        report(0.181)
        var compact=[String:(Int,ModelEntity)]()
        let inside=try await finishes.environment("Studio")
        report(0.212)
        let outside=try await finishes.environment("Alps")
        let warmLight=Entity()
        warmLight.components.set(ImageBasedLightComponent(source:.single(inside),intensityExponent:-0.201))
        primer.addChild(warmLight)
        var booth=ImageBasedLightComponent(source:.single(inside),intensityExponent:-0.201)
        booth.inheritsRotation=true
        lights.components.set(booth)
        var daylight=ImageBasedLightComponent(source:.single(outside),intensityExponent:-0.642)
        daylight.inheritsRotation=true
        sun.components.set(daylight)
        sun.name="Alps"
        lights.name="Pit light field"
        rig.name="01"
        garage.name="Crew"
        world.name="Circuit reference"
        track.name="Alpenring"
        room.addChild(rig);room.addChild(world)
        basecoat=WorkshopBase(room)
        rig.addChild(skin);rig.addChild(train)
        world.addChild(track);world.addChild(garage)
        world.addChild(sun);world.addChild(lights)
        // The brightest texel in the captured HDR map is at 60% longitude
        // and 26% latitude. Keep shadows anchored to that direction in track space.
        // Keep a single lit pipeline throughout. Creating the first sun on the
        // ignition frame can briefly discard the PBR pass on a cold pipeline.
        daylightKey.light.intensity=0.1
        daylightKey.light.color=UIColor(red:1,green:0.935,blue:0.831,alpha:1)
        var casting=DirectionalLightComponent.Shadow(shadowProjection:.automatic(maximumDistance:69),depthBias:0.34,cullMode:nil)
        if #available(visionOS 27.0,*) {casting.cascades = .fixed(3,bias:0.32)}
        daylightKey.shadow=casting
        daylightKey.orientation=simd_quatf(from:XYZ(0,0,-1),to:unit(XYZ(-0.42854,-0.68508,0.58908)))
        daylightKey.name="Sun · 43°"
        daylightKey.isEnabled=true
        world.addChild(daylightKey)
        skin.addChild(yoke)
        track.isEnabled=false
        try Task.checkCancellation()
        report(0.227)
        var partsToStudy=[Link]()
        for (i,s) in pack.spec.surfaces.enumerated() {
            try Task.checkCancellation()
            let g=pack.spec.groups[i]
            let machine=i<254 && (Self.motorStems.contains(g.family) || g.family=="Axles" || g.family=="Under")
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
            pack.exposure.withUnsafeBytes { source in
                mesh.withUnsafeMutableBytes(bufferIndex:skylight) { dst in
                    if machine {
                        let start=s.exposureAt*8,end=start+s.vertices*8
                        machineUV.withUnsafeBytes { (uv:UnsafeRawBufferPointer) in
                            dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:uv[start..<end]))
                        }
                    } else {
                        let target=dst.bindMemory(to:SIMD2<Float>.self)
                        for j in 0..<s.vertices {
                            target[j]=SIMD2((Float(source[s.exposureAt+j])+0.5)*(1.0/256.0),0.5)
                        }
                    }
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
            let parts=try s.slots.map { entry -> any Material in
                if machine && entry.paint=="Enamel" {return tooling}
                guard let material=finishes.paint[entry.paint] else {throw StageFault.art(entry.paint)}
                return material
            }
            let obj=ModelEntity(mesh:try await MeshResource(from:mesh),materials:parts)
            obj.name=g.name
            let outdoor=["course","lamp","horizon"].contains(g.lane)
            let source=Self.motorStems.contains(g.family) ? toolLight:(outdoor ? sun:lights)
            obj.components.set(ImageBasedLightReceiverComponent(imageBasedLight:source))
            if !outdoor {
                for slot in s.slots where finishes.paint[slot.paint] is PhysicallyBasedMaterial {
                    let key=slot.paint+(s.basisAt == nil ? "U":"T")
                    if (compact[key]?.0 ?? Int.max)>s.elements {compact[key]=(s.elements,obj)}
                }
            }
            if !outdoor && !Self.motorStems.contains(g.family) && g.name != "HaloPin" {
                basecoat?.finish(obj)
            }
            if Self.skinStems.contains(g.family) || g.lane=="steer" {
                let center=(s.maximum.z+s.minimum.z)*0.5+g.origin.z
                crossings.append((center,obj))
            }
            let q=Link(rig:g,node:obj)
            if Self.skinStems.contains(g.family) || Self.motorStems.contains(g.family) {partsToStudy.append(q)}
            obj.position=g.origin
            if ["wheel","car"].contains(g.lane) {movers.append(q)}
            if g.family=="Axles" {
                let suffix=String(g.name.dropFirst(2))
                let moves=["Disc","Rim","Slick","Cover","Lock"].contains(suffix)
                let corner=(g.name.hasPrefix("F") ? 0:2)+(g.origin.x>0 ? 1:0)
                hubs.append(Hub(node:obj,front:corner<2,rolling:moves,inside:g.origin.x>0 ? 1:-1,corner:corner,rest:g.origin))
            }
            if g.family=="Under",["BottomFork","Linkage","TrackRod"].contains(String(g.name.dropFirst(2))) {
                let right=g.name.prefix(2).last=="R",front=g.name.first=="F"
                let corner=(front ? 0:2)+(right ? 1:0)
                let side:Float=right ? 1:-1
                let joint=g.name.hasSuffix("Linkage")
                let lateral:Float=joint ? 0.112:0.139
                let height:Float=joint ? (front ? 0.277:0.496):0.366
                let pivot=XYZ(lateral*side,height,front ? -1.700:1.900)
                let travel=side*((front ? 0.827:0.798)-0.154-lateral)
                rods.append(Wishbone(node:obj,corner:corner,pivot:pivot,travel:travel,rest:g.origin))
            }
            if g.name.hasSuffix("Slick") {
                var variants=[parts]
                for mask in films {
                    let v:[any Material]=zip(s.slots,parts).map { entry,base in mask[entry.paint] ?? base }
                    variants.append(v)
                }
                slicks.append((obj,variants))
            }
            if g.name=="HaloPin" {pin=obj}
            if g.name=="Airbrake" {wing=q}
            if g.name=="Helm1" || g.name=="Shield1" {pilot.append(obj)}
            switch g.lane {
            case "course":
                track.addChild(obj)
                let center=g.origin+(s.maximum+s.minimum)*0.5
                let size=simd_length(s.maximum-s.minimum)*0.5
                let radius:Float
                switch g.family {
                case "Pits","Paddock":radius=290
                case "Margins":radius=203
                case "Highway":radius=356
                case "Timing":radius=418
                case "TreeLine":radius=472
                case "Terraces":radius=489
                default:radius=535
                }
                sections.append(Section(node:obj,center:center,reach:radius+size))
            case "horizon":
                obj.scale=XYZ(repeating:12.4)
                obj.components.set(DynamicLightShadowComponent(castsShadow:false))
                obj.isEnabled=false
                room.addChild(obj);sky=obj
            case "lamp":
                guard let t=g.name.last?.wholeNumberValue,lamps.indices.contains(t) else {throw StageFault.art("信号灯")}
                lamps[t]=obj;garage.addChild(obj)
            case "steer":
                steer=g;obj.position = .zero;yoke.addChild(obj)
            case "shutter":
                shutter=q;garage.addChild(obj)
            default:
                if Self.motorStems.contains(g.family) {train.addChild(obj)}
                else if Self.skinStems.contains(g.family) {skin.addChild(obj)}
                else {garage.addChild(obj)}
            }
            if i%7==0 {
                report(0.23+0.434*Double(i+1)/Double(pack.spec.surfaces.count))
                await Task.yield()
            }
        }
        guard slicks.count==4,hubs.count==30,rods.count==12,train.children.count==166,pilot.count==2,lamps.allSatisfy({$0 != nil}),
              shutter != nil, steer != nil,sky != nil else {throw StageFault.art("一号车 · 传动组件")}
        crossings.sort{$0.at < $1.at}
        let rear=try await PitRear(dir);rearField=rear
        for (i,sign) in [Float(-1),Float(1)].enumerated() {
            mirrors.append(try await MirrorGlass(side:sign,coatings:finishes,root:skin,feed:rear.ports[i]))
        }
        // Compile the exact material + vertex layout variants inside the grip.
        // All samples share their mesh buffers. The entire subtree is removed
        // from rendering as soon as the visitor crosses the threshold.
        var seen=Set<ObjectIdentifier>()
        for (_,member) in compact.values where seen.insert(ObjectIdentifier(member)).inserted {
            let node=member.clone(recursive:false)
            node.position = .zero
            node.scale=XYZ(repeating:0.00013)
            node.components.set(ImageBasedLightReceiverComponent(imageBasedLight:warmLight))
            node.components.set(DynamicLightShadowComponent(castsShadow:false))
            primer.addChild(node)
        }
        report(0.681)
        let floor=try await finishes.pigment(in:garage)
        basecoat?.finish(floor)
        softbox=try await PitShadows.prepare(dir,in:skin)
        study=try await MotorStudy(in:rig,maps:finishes,folder:dir)
        runningBench=try await CrankBench(train:train,parts:movers,coats:finishes)
        magnifier=try DetailStage(room:room,links:partsToStudy,light:toolLight)
        report(0.707)
        seals=try await HelmetKit(in:room,source:pilot,coatings:finishes)
        seals?.preflight(in:primer)
        instruments=try await RacePanel(room:room,yoke:yoke,route:route,finishes:finishes)
        try await sfx.load(rig)
        #if DEBUG && targetEnvironment(simulator)
        importedBlocks=finishes.blocks
        #endif
        reset()
        report(0.765)
    }
    func showDetail(_ id:DetailGroup) {
        closeStudy=true;detailID=id
        magnifier?.select(id)
    }
    func endDetail() {
        closeStudy=false;detailID=nil;aperture=0
        magnifier?.clear()
    }
    func rotateDetail(_ hands:ServiceHands) {
        aperture=hands.opening
        magnifier?.show(hands.angle,hands.tilt,hands.opening)
    }
    func reset() {
        endDetail()
        entered=false
        basecoat?.stop()
        station = .arrival
        sfx.cut()
        previous=nil;lastCount = -1;lastGreen=false;previousOpacity = -1
        for wheel in hubs {
            wheel.node.position=wheel.rest
            wheel.node.orientation=simd_quatf(angle:0,axis:up)
        }
        for rod in rods {
            rod.node.position=rod.rest
            rod.node.orientation=simd_quatf(angle:0,axis:up)
        }
        lastLocation=XYZ(repeating:10000)
        place(PitRun(circuit:circuit),previous:nil,clock:0,room:rig.parent,head:nil,reduced:false)
    }
    func cross(at eye:XYZ?=nil) {
        entered=true
        if let eye {basecoat?.willEnter(eye:eye)}
    }
    func primeOptics(_ stop:PitView) {
        station=stop
        for mirror in mirrors {mirror.update(using:stop == .cockpit ? stop.eye:nil)}
    }
    func pulse(_ s:PitRun,clock:Double,room:Entity,head:simd_float4x4?,reduced:Bool) {
        place(s,previous:previous,clock:clock,room:room,head:head,reduced:reduced)
        if entered,let head {
            basecoat?.update(clock:clock,eye:room.orientation.inverse.act(head.point-room.position),view:station)
        }
        if entered && sound {
            sfx.detail(detailID,aperture:aperture,clock:clock)
            sfx.fire(previous,s,clock:clock,yaw:lastTurn)
        }
        previous=s
    }
    #if DEBUG && targetEnvironment(simulator)
    func measure(_ light:Float) {
        daylightKey.light.intensity=light
    }
    #endif
    private func illumination(_ metres:Float) {
        guard let shutter else {return}
        let level=metres+shutter.rig.origin.z
        while nextCrossing<crossings.count && crossings[nextCrossing].at<level {
            crossings[nextCrossing].part.components.set(ImageBasedLightReceiverComponent(imageBasedLight:sun))
            nextCrossing+=1
        }
        while nextCrossing>0 && crossings[nextCrossing-1].at>=level {
            nextCrossing-=1
            crossings[nextCrossing].part.components.set(ImageBasedLightReceiverComponent(imageBasedLight:lights))
        }
    }
    private func outdoors(_ run:PitRun) {
        let visible=study?.isolated != true && (run.shutter>0 || (run.step == .ignition && run.fireTime>0.23))
        if track.isEnabled != visible {
            track.isEnabled=visible;sky?.isEnabled=visible
            lastLocation=XYZ(repeating:10000)
        }
        let strength:Float=visible ? smooth(0.003,0.366,run.shutter):0
        if shutterLight != strength {
            shutterLight=strength
            daylightKey.light.intensity=0.1+12149.9*strength
        }
        let d=run.drive,a=d.at
        let road=a.local.inverse
        if visible || world.position != .zero {
            world.orientation=road
            world.position=road.act(-a.p)
            sky?.orientation=road
        }
        if !visible {
            illumination(0)
            let on=study?.isolated != true
            if garage.isEnabled != on {garage.isEnabled=on}
            return
        }
        illumination(Float(d.odometer))
        if simd_distance_squared(a.p,lastLocation)>10.24 {
            lastLocation=a.p
            let nearby=simd_length_squared(a.p)<106*106
            if garage.isEnabled != nearby {garage.isEnabled=nearby}
            for r in sections {
                let active=simd_distance_squared(r.center,a.p)<r.reach*r.reach
                if r.node.isEnabled != active {r.node.isEnabled=active}
            }
        }
    }
    private func place(_ s:PitRun, previous old:PitRun?,clock:Double,room:Entity?,
                       head:simd_float4x4?,reduced:Bool) {
        let chassis=old?.car != s.car,wheel=old?.frontLeft != s.frontLeft
        if chassis || wheel {
            for part in movers {
                let rim=part.rig.lane=="wheel"
                if rim ? !wheel:!chassis {continue}
                let (p,q)=part.rig.pose(rim ? s.frontLeft:s.car)
                part.node.position=p;part.node.orientation=q
            }
        }
        let isolate=station == .engine && s.step == .car
        let display=station == .display
        let studio=display || station == .engine
        let onboard=s.isInsideCar && station != .chase
        let shortAngle=atan2(sin(standAngle),cos(standAngle))
        let yaw:Float=isolate ? shortAngle*(1-smooth(0.086,0.452,s.car)):0
        if yaw != lastTurn {
            let centre=XYZ(0,0,1.14)
            let q=simd_quatf(angle:yaw,axis:up)
            let p=centre-q.act(centre)
            train.orientation=q;train.position=p
            study?.stand.orientation=q;study?.stand.position=p
            lastTurn=yaw
        }
        let offset:Float=display ? shortAngle:0
        if displayTurn != offset {
            rig.orientation=simd_quatf(angle:offset,axis:up)
            displayTurn=offset
        }
        runningBench?.set(s)
        study?.update(studio,phase:display ? 1:s.car,section:closeStudy ? 1:s.section)
        let opacity:Float=isolate ? smooth(0.497,0.864,s.car):1
        if previousOpacity != opacity {
            skin.isEnabled=opacity>0.006
            if opacity>0.994 {skin.components.remove(OpacityComponent.self)}
            else {skin.components.set(OpacityComponent(opacity:opacity))}
            previousOpacity=opacity
        }
        // Cowl and fully closed diffuser hide the moving internals when racing.
        let hidden=onboard || closeStudy
        if train.isEnabled == hidden {train.isEnabled = !hidden}
        if old==nil || previousOnboard != onboard {
            previousOnboard=onboard
            if onboard {pin?.components.set(OpacityComponent(opacity:0.195))}
            else {pin?.components.remove(OpacityComponent.self)}
        }
        if let steer, chassis || s.isInsideCar || old?.isInsideCar==true {
            var (p,rotation)=steer.pose(s.car)
            if s.running && !reduced {
                let excitation=sat(s.rpm/12500)*0.00036+0.00008
                p.y+=excitation*sin(97.6*s.fireTime)
                p.z+=excitation*cos(57.34*s.fireTime)
            }
            yoke.position=p
            yoke.orientation=rotation*simd_quatf(angle:s.steer,axis:column)
        }
        if let wing,s.complete,(s.drive.flap != old?.drive.flap || chassis) {
            let q=s.drive.flapMotion
            wing.node.position=LapDrive.hinge+q.act(wing.rig.origin-LapDrive.hinge)
            wing.node.orientation=q
        }
        let film=s.green ? s.drive.exposure(after:shutterIndex):0
        if film != shutterIndex {
            shutterIndex=film
            for tyre in slicks { tyre.node.model?.materials=tyre.levels[film] }
        }
        if s.complete && (chassis || wheel || s.isInsideCar || old?.isInsideCar==true) {
            let a=s.green ? s.drive.shaft:s.steer*0.262
            let height=s.drive.wheelLift
            if old?.drive.wheelLift != height || chassis || wheel {
                for r in rods {
                    let q=simd_quatf(angle:atan(height[r.corner]/r.travel),axis:XYZ(0,0,1))
                    r.node.position=r.pivot+q.act(r.rest-r.pivot)
                    r.node.orientation=q
                }
                for h in hubs {h.node.position=h.rest+up*height[h.corner]}
            }
            for h in hubs {
                var q=simd_quatf(angle:0,axis:up)
                if h.front {
                    let deflection=atan(tan(a)/(1+h.inside*0.827*tan(a)/3.6))
                    q=simd_quatf(angle:deflection,axis:up)
                }
                if h.rolling {q=q*simd_quatf(angle:s.drive.wheel,axis:XYZ(1,0,0))}
                h.node.orientation=q
            }
        }
        if let shutter,old?.shutter != s.shutter {
            let (p,q)=shutter.rig.pose(1-s.shutter)
            shutter.node.position=p;shutter.node.orientation=q
        }
        outdoors(s)
        let read=PitClock(s)
        if lastCount != read.lightCount || lastGreen != read.roadGreen {
            for (i,l) in lamps.enumerated(){l?.isEnabled=read.enabled(i)}
            lastCount=read.lightCount;lastGreen=read.roadGreen
        }
        softbox?.present(wheel:s.wheel,car:s.car)
        let eye:XYZ?
        if let head,let room,s.complete {
            let x=room.orientation.inverse.act(head.point-room.position)
            eye=abs(x.x)<0.46 && x.z > -0.38 && x.z<0.64 ? x:nil
        } else {eye=nil}
        if eye != nil {rearField?.redraw(s,clock:clock)}
        for mirror in mirrors {mirror.update(using:eye,run:s,clock:clock)}
        let seated=entered && onboard
        seals?.update(s,active:seated,chase:entered && s.isInsideCar && station == .chase,room:room,head:head,reduced:reduced)
        instruments?.show(s,now:clock,inside:seated,room:room,head:head)
    }
}
