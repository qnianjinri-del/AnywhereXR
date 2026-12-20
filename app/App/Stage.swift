import Foundation
import Metal
import RealityKit
import UIKit
import CoreImage
import ImageIO
import QuartzCore

@MainActor enum Art {
    static let folder = Bundle.main.resourceURL!.appendingPathComponent("Art",isDirectory:true)
    static func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    static let items = ["Sky","Walk","Course","Perimeter","Stair","Flights","Screen","Orders","Eaves","Towers","Basin","Banks","Bronze","Source","Volutes","Steles","Cistern","Marbles","Boundary","Branches"] + (0..<8).map { "Leaves\($0)" }
}

@MainActor final class Swatches {
    private var colors: [String:UnlitMaterial] = [:]
    private var programs: [Int:ShaderGraphMaterial] = [:]
    private var detail: TextureResource?
    private var fallback = false
    private lazy var reducer = CIContext(options:[.cacheIntermediates:false])
    /// A small, achromatic material for the stereo depth reserve at entry.
    /// Source images are subsampled during decode, before greyscale conversion.
    func undercoat(_ key:String) async throws -> UnlitMaterial {
        if let ready=colors[key+"-entry"] { return ready }
        var m=try await material(key)
        let url=Art.file(key+(key=="Leaves" ? ".png":".jpg"))
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceThumbnailMaxPixelSize:1024,
                                    kCGImageSourceShouldCacheImmediately:true]
        if let src=CGImageSourceCreateWithURL(url as CFURL,nil),
           let reduced=CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) {
            let gray=CIImage(cgImage:reduced).applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:0.0])
            if let image=reducer.createCGImage(gray,from:gray.extent) {
                let map=try await TextureResource(image:image,options:.init(semantic:.color))
                m.color = .init(tint:.white,texture:.init(map))
            }
        }
        colors[key+"-entry"]=m
        return m
    }
    private struct Shader {
        let object: ModelEntity
        let strength: Float
        let bed: Bool
        let sky: Bool
        var render: ShaderGraphMaterial
    }
    private var graphs: [Shader] = []
    private var pairs: [(ModelEntity,UnlitMaterial,UnlitMaterial)] = []
    private var last = SIMD3<Float>(repeating:-1)
    private var lastLift:Float = -1
    private let twin:Set<String>=["Cistern","Steles","Volutes"]
    private func strength(_ key:String) -> Float {
        switch key {
        case "Sky","Branches","Leaves","Tussocks": return 0
        case "Bronze","Source","Marbles","West","Eaves": return 0.78
        default: return 1.95
        }
    }
    func surface(_ key:String, flying:Bool=false) async throws -> any Material {
        let light = try await material(key)
        let main = twin.contains(key) ? try await material(key+"Day") : light
        if #available(visionOS 27.0,*),!fallback,let first=light.color.texture,let day=main.color.texture {
            let leaf=key=="Leaves"
            let bed=key=="Cistern" || key=="Marbles"
            let page=bed ? 4 : (flying ? 3 : (leaf ? 1: (key=="Walk" || key=="Course" ? 2:0)))
            do {
                if detail == nil { detail=try await TextureResource(contentsOf:Art.file("Pores.png"),options:.init(semantic:.raw)) }
                if programs[page]==nil {
                    let contact=(page==2 || bed) ? try await TextureResource(contentsOf:Art.file(bed ? "Cradle.png":"Contacts.png"),options:.init(semantic:.raw)) : nil
                    programs[page]=try await Granite.make(day,first,detail!,leaf:leaf,contact:contact,flying:flying,bed:bed)
                }
                if var mat=programs[page] {
                    try mat.setParameter(name:"Illumination",value:.texture(day))
                    try mat.setParameter(name:"FirstLight",value:.texture(first))
                    try mat.setParameter(name:"Season",value:.simd4Float(SIMD4<Float>(0,0,0,bed ? 0:strength(key))))
                    #if DEBUG && targetEnvironment(simulator)
                    let file=URL.cachesDirectory.appendingPathComponent("GardenSizes.txt")
                    let log=(try? String(contentsOf:file,encoding:.utf8)) ?? ""
                    try? (log + "detail \(key)\n").write(to:file,atomically:true,encoding:.utf8)
                    #endif
                    return mat
                }
            } catch {
                fallback=true
                #if DEBUG && targetEnvironment(simulator)
                let log=URL.cachesDirectory.appendingPathComponent("GraphIssue.txt")
                try? "\(error)".write(to:log,atomically:true,encoding:.utf8)
                #endif
            }
        }
        return try await monochrome(key)
    }
    // Older runtimes can still present the two light states and an achromatic
    // beginning. Only the procedural colour wave and moving shadows need 27.
    private func monochrome(_ key:String) async throws -> UnlitMaterial {
        if let m=colors[key+"-silver"] { return m }
        var m=try await material(key)
        let url=Art.file(key+(key=="Leaves" ? ".png":".jpg"))
        if let photo=CIImage(contentsOf:url) {
            let gray=photo.applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:0.0])
            if let image=CIContext().createCGImage(gray,from:gray.extent) {
                let res=try await TextureResource(image:image,options:.init(semantic:.color))
                m.color = .init(tint:.white,texture:.init(res))
            }
        }
        colors[key+"-silver"]=m
        return m
    }
    func register(_ obj: ModelEntity,key:String,material:any Material) {
        if let m=material as? ShaderGraphMaterial {
            graphs.append(.init(object:obj,strength:strength(key),bed:key=="Cistern" || key=="Marbles",sky:key=="Sky",render:m))
        } else if let initial=material as? UnlitMaterial,let end=colors[twin.contains(key) ? key+"Day":key] {
            pairs.append((obj,initial,end))
        }
    }
    func date(_ book:Restoration,reduced:Bool) {
        let state=XYZ(book.mineral,book.pigment,reduced ? -book.fraction : book.fraction)
        let localOnly=state==last
        if localOnly && lastLift==book.lift { return }
        if last.y<0 || (last.y<0.48) != (state.y<0.48) {
            for (object,first,last) in pairs { object.model?.materials=[state.y<0.48 ? first : last] }
        }
        last=state;lastLift=book.lift
        for i in graphs.indices {
            if localOnly && !graphs[i].bed { continue }
            let z=graphs[i].bed ? book.lift:graphs[i].strength
            do {
                // The scale of a ray that crosses a stone is wrong on the
                // 168-metre sky sphere. Its moving HDR clouds carry the time change.
                var lighting=state
                if graphs[i].sky { lighting.z=0 }
                try graphs[i].render.setParameter(name:"Season",value:.simd4Float(SIMD4(lighting,z)))
                graphs[i].object.model?.materials = [graphs[i].render]
            } catch { continue }
        }
    }
    func material(_ key: String) async throws -> UnlitMaterial {
        if let m = colors[key] { return m }
        let name = key + (["Lime","Leaves","Silver"].contains(key) ? ".png" : ".jpg")
        let texture = try await TextureResource(contentsOf:Art.file(name),options:.init(semantic:.color))
        var m = UnlitMaterial(applyPostProcessToneMap:false)
        let sampler = MTLSamplerDescriptor()
        sampler.minFilter = .linear; sampler.magFilter = .linear; sampler.mipFilter = .linear
        sampler.maxAnisotropy = ["Walk","Course","Basin","Banks","Stair","Flights","West","Cistern","Steles","Volutes","StelesDay","VolutesDay","CisternDay"].contains(key) ? 12 : 6
        sampler.sAddressMode = key == "Eddy" || key == "Sky" ? .repeat : .clampToEdge
        sampler.tAddressMode = .clampToEdge
        m.color = .init(tint:.white,texture:.init(texture,sampler:.init(sampler)))
        #if DEBUG && targetEnvironment(simulator)
        let whereTo = URL.cachesDirectory.appendingPathComponent("GardenSizes.txt")
        let log = (try? String(contentsOf:whereTo,encoding:.utf8)) ?? ""
        try? (log + "\(key) \(texture.width) \(texture.height)\n").write(to:whereTo,atomically:true,encoding:.utf8)
        #endif
        m.faceCulling = .none
        switch key {
        case "Leaves":
            m.opacityThreshold = 0.325
        case "Lime":
            m.blending = .transparent(opacity: .init(floatLiteral: 0.97))
            m.writesDepth = false
        case "Silver":
            m.blending = .transparent(opacity: .init(floatLiteral: 0.91))
            m.writesDepth = false
        default: break
        }
        colors[key] = m
        return m
    }
}

/// The vertex and index buffers are shared with the independent asset checker in Tests.
@MainActor final class Prop {
    let storage: LowLevelMesh
    let object: ModelEntity
    static func buffer(n: Int, i: Int, flying: Bool = false) throws -> LowLevelMesh {
        var attributes:[LowLevelMesh.Attribute]=[
            .init(semantic:.position,format:.float3,offset:0),
            .init(semantic:.uv0,format:.float2,offset:12)
        ]
        if flying { attributes.append(.init(semantic:.uv1,format:.half2,offset:20)) }
        let stride = flying ? MemoryLayout<FlyingVertex>.stride : MemoryLayout<Vertex>.stride
        let desc = LowLevelMesh.Descriptor(vertexCapacity:n,vertexAttributes:attributes,
            vertexLayouts:[.init(bufferIndex:0,bufferStride:stride)],indexCapacity:i,indexType:.uint32)
        return try LowLevelMesh(descriptor:desc)
    }
    private init(_ store: LowLevelMesh, _ name: String, _ bounds: BoundingBox, _ material: any Material) async throws {
        storage = store
        store.parts.replaceAll([.init(indexCount:store.indexCapacity, bounds:bounds)])
        let resource = try await MeshResource(from:store)
        let e = ModelEntity(mesh:resource,materials:[material])
        e.name = name
        object = e
    }
    convenience init(_ name: String, material: any Material, moving: Bool=false) async throws {
        let mesh = try ArchiveMesh(url:Art.file(name+".wtr"))
        let buffer = try Self.buffer(n:mesh.nv,i:mesh.ni,flying:moving)
        mesh.bytes.withUnsafeBytes { raw in
            buffer.withUnsafeMutableBytes(bufferIndex:0) { dst in
                if moving {
                    let input=raw.baseAddress!.advanced(by:40).assumingMemoryBound(to:Vertex.self)
                    let output=dst.baseAddress!.assumingMemoryBound(to:FlyingVertex.self)
                    for j in 0..<mesh.nv { output[j]=FlyingVertex(input[j]) }
                } else { dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:raw[40..<mesh.boundary])) }
            }
            buffer.withUnsafeMutableIndices { dst in
                dst.copyMemory(from:UnsafeRawBufferPointer(rebasing:raw[mesh.boundary...]))
            }
        }
        let radius=XYZ(repeating:72)
        let box=BoundingBox(min:moving ? -radius:mesh.low,max:moving ? radius:mesh.high)
        try await self.init(buffer,name,box,material)
    }
    convenience init(_ mesh: Surface, name: String, material: any Material, radius: Float = 1, flying:Bool = false) async throws {
        let buffer = try Self.buffer(n:mesh.count, i:mesh.indices.count,flying:flying)
        buffer.withUnsafeMutableBytes(bufferIndex:0) { dst in
            if flying {
                let output=dst.baseAddress!.assumingMemoryBound(to:FlyingVertex.self)
                for j in 0..<mesh.count { output[j]=FlyingVertex(mesh.vertices[j]) }
            } else { mesh.vertices.withUnsafeBytes { dst.copyMemory(from:$0) } }
        }
        buffer.withUnsafeMutableIndices { dst in mesh.indices.withUnsafeBytes { dst.copyMemory(from:$0) } }
        let high = XYZ(repeating:radius)
        try await self.init(buffer,name,.init(min:-high,max:high),material)
    }
    func refresh(_ s: borrowing Surface) {
        storage.withUnsafeMutableBytes(bufferIndex:0) { dst in
            s.vertices.withUnsafeBytes { dst.copyMemory(from:$0) }
        }
    }
}

@MainActor final class FountainStage {
    let root = Entity()
    let world = Entity()
    let courtyard = Entity()
    private let stoneBase = Entity()
    private var bridgeFrames = 0
    private var bridgeUntil = 0.0
    private var lastBridge = 0.0
    private var reserveSky:ModelEntity?
    private var reserveStone:ModelEntity?
    private let depthFactor: Float = 1.004
    let doorway = Entity()
    let wrist = Entity()
    let chimes = Voices()
    var gate: Prop!
    var veil: Prop!
    var beam: Prop!
    var jets: Prop!
    var ripples: Prop!
    var streak: Prop!
    var flare: Prop!
    var wake: Prop!
    var paths: Promenade!
    var bubbles: [Entity] = []
    var blink: ModelEntity!
    let window = XYZ(0,0.065,-0.179)
    var lamp: XYZ { wrist.position + wrist.orientation.act(window*wrist.scale) }
    var nozzle: Fountains!
    var wave: Mirror!
    var spring = Spring()
    var braid = ThreadOfLight()
    private let swatch = Swatches()
    private var scenery: [Prop] = []
    private var assembly: Orchestra!
    private var sky: ModelEntity!
    private var studyObject: FirstStone!
    private var previousWater = false
    var selection: Entity? { studyObject?.handle }
    private var lastWater: Double = -10
    private var lastRim: Double = -10

    private(set) var orbit:OrbitStage?
    private(set) var pit:PitStage?

    func load(_ destination:PortOfCall, report: (Double) -> Void) async throws {
        root.name = "任意门 · "+destination.code
        world.name = "门内"
        courtyard.name = destination.rawValue
        doorway.name = "涌泉门"
        wrist.name = "Y·018 传送器"
        world.components.set(WorldComponent())
        world.addChild(courtyard)
        stoneBase.name = "石作底色"
        stoneBase.scale = XYZ(repeating:depthFactor)
        stoneBase.isEnabled = false
        courtyard.addChild(stoneBase)
        for obj in [world,doorway,wrist] { root.addChild(obj) }
        if destination == .orbit {
            let orbital=OrbitStage()
            orbit=orbital
            try await orbital.load(into:courtyard,report:report)
            orbital.prime(wrist)
        } else if destination == .paddock {
            let pit=PitStage()
            self.pit=pit
            try await pit.load(into:courtyard,report:report)
            pit.primeAtGrip(wrist)
        } else {
            assembly=try Orchestra(Art.folder)
            paths = try Promenade(Art.file("Paths.grid"))
            // First use of the stone graph outside the portal needs its own render
            // pipeline. Prepare one two-triangle swatch per instance inside the opaque
            // grip before the garden appears, sharing all of the actual textures.
            var priming = Surface()
            priming.vertices = [Vertex(XYZ(-0.004,-0.004,0),0,0),Vertex(XYZ(0.004,-0.004,0),1,0),
                                Vertex(XYZ(0.004,0.004,0),1,1),Vertex(XYZ(-0.004,0.004,0),0,1)]
            priming.indices = [0,1,2,0,2,3]
            for (index,name) in Art.items.enumerated() {
                let key = name.hasPrefix("Leaves") ? "Leaves" : (name=="Boundary" ? "Perimeter" : name)
                let m = try await swatch.surface(key,flying:assembly.animated(name))
                let part = try await Prop(name,material:m,moving:assembly.animated(name))
                if name=="Sky" { sky=part.object }
                try assembly.register(part,name)
                swatch.register(part.object,key:key,material:m)
                if m is ShaderGraphMaterial {
                    let primer = try await Prop(priming,name:"Prime_"+key,material:m,radius:0.009,flying:assembly.animated(name))
                    primer.object.position = XYZ(0,0.070,Float(index)*0.0002)
                    wrist.addChild(primer.object)
                    scenery.append(primer)
                    // Both render contexts use the same geometry. This layer can draw
                    // while the custom materials are compiled in the new context.
                    let back = part.object.clone(recursive:false)
                    back.name = "Base_"+key
                    back.model?.materials = [try await swatch.undercoat(key)]
                    if name=="Sky" { reserveSky=back }
                    stoneBase.addChild(back)
                }
                courtyard.addChild(part.object)
                scenery.append(part)
                report(Double(index+1)*0.71/Double(Art.items.count))
                await Task.yield()
            }
            try assembly.validate()
            studyObject = try await FirstStone(parent:courtyard,swatch:swatch)
            if let stone=studyObject.reserve() {
                stone.model?.materials=[try await swatch.undercoat("West")]
                reserveStone=stone
                stoneBase.addChild(stone)
            }
            let flows = try Works.read(Art.folder)
            nozzle = Fountains(flows)
            nozzle.sample(4.5,eye:XYZ(0,1.6,17.6))
            jets = try await Prop(nozzle.s,name:"121 · 喷流",material:swatch.material("Silver"),radius:21)
            courtyard.addChild(jets.object)
            wave = Mirror(try ArchiveMesh(url:Art.file("Pond.wtr")).unpack())
            wave.sample(4.5,eye:XYZ(0,1.6,17.6))
            ripples = try await Prop(wave.s,name:"池水",material:swatch.material("Ripples"),radius:21)
            courtyard.addChild(ripples.object)
        }
        report(0.80)

        var disc = Surface()
        disc.vertices.append(Vertex(.zero))
        for i in 0..<192 {
            let a = tau*Float(i)/192
            disc.vertices.append(Vertex(XYZ(cos(a),sin(a),0)))
            disc.triangle(0,i+1,(i+1)%192+1)
        }
        var aperture = PortalMaterial()
        aperture.faceCulling = .none
        gate = try await Prop(disc,name:"视口",material:aperture,radius:1.01)
        gate.object.components.set(PortalComponent(target:world,clippingMode:.disabled,crossingMode:.disabled))
        doorway.addChild(gate.object)
        veil = try await Prop(spring.s,name:"回旋面",material:swatch.material("Eddy"),radius:2.8)
        streak = try await Prop(spring.paint,name:"涡流与星沫",material:swatch.material("Foam"),radius:2.8)
        flare = try await Prop(spring.glow,name:"涡缘",material:swatch.material("Lime"),radius:2.8)
        for item in [veil,streak,flare] { doorway.addChild(item!.object) }
        beam = try await Prop(braid.s,name:"流光",material:swatch.material("Lime"),radius:40)
        wake = try await Prop(braid.tip,name:"光核",material:swatch.material("Foam"),radius:40)
        root.addChild(beam.object); root.addChild(wake.object)
        report(0.87)
        let ink = try await swatch.material("Gouache")
        var outline = ink
        outline.faceCulling = .back
        var shine = ink
        shine.faceCulling = .back
        shine.blending = .transparent(opacity:.init(floatLiteral:0.215))
        shine.writesDepth = false
        let shell = try await Prop("Finder",material:ink)
        let lines = try await Prop("InkHull",material:outline)
        let glass = try await Prop("Phial",material:shine)
        let pearl = try await Prop("Froth",material:ink)
        let light = try await Prop("Pulse",material:ink)
        scenery += [shell,lines,glass,pearl,light]
        for item in [shell,lines,glass,light] { wrist.addChild(item.object) }
        blink = light.object
        blink.isEnabled = false
        for _ in 0..<26 {
            let dot = pearl.object.clone(recursive:false)
            wrist.addChild(dot)
            bubbles.append(dot)
        }
        report(0.94)
        try await chimes.prepare(root:root,portalOnly:pit != nil || orbit != nil)
        reset()
        report(1)
    }
    func reset() {
        chimes.dry()
        previousWater=false
        if let orbit {orbit.reset()} else if let pit {
            pit.reset()
        } else {
            jets.object.isEnabled=false; ripples.object.isEnabled=false
            studyObject.reset()
            swatch.date(Restoration(),reduced:false)
            sky.orientation=simd_quatf(angle:-1.23,axis:up)
            assembly.perform(0,eye:nil)
        }
        stoneBase.isEnabled = false
        bridgeFrames = 0
        doorway.isEnabled = false
        wrist.isEnabled = false
        beam.object.isEnabled = false; wake.object.isEnabled = false
        gate.object.isEnabled = false
        world.addChild(courtyard)
        courtyard.isEnabled = false
        lastRim = -10; lastWater = -10
    }
    func position(_ target: Vantage, base: ViewBase) {
        let rot = base.yaw * target.bearing
        courtyard.orientation = rot
        var foot=target.eye
        if target.fixedLookout { foot.y += 1.62-base.eyeHeight }
        courtyard.position = base.foot - rot.act(foot)
    }
    func placeCar(_ view:PitView,base:ViewBase,insideGate:Bool=false) {
        pit?.primeOptics(view)
        let rot=base.yaw * view.bearing
        var eye=view.eye
        // A walk through the opening advances the visitor by the actual door distance.
        // Keep the first floating tyre out of the doorway even at standing height.
        if insideGate { eye += view.bearing.inverse.act(XYZ(0,0,0.31)) }
        courtyard.orientation=rot
        courtyard.position=base.foot + up*base.eyeHeight - rot.act(eye)
    }
    func positionForFitting(base:ViewBase) {
        // Locked to the floor. Physical head motion is not replayed into the room.
        let q=base.yaw * HelmetFitting.bearing
        courtyard.orientation=q
        courtyard.position=base.foot + up*base.eyeHeight - q.act(HelmetFitting.eye)
    }
    func appear(_ door: WaterDoor) {
        if orbit != nil {
            orbit?.approach()
            courtyard.orientation=door.base.yaw
            courtyard.position=door.base.foot+up*door.base.eyeHeight-door.base.yaw.act(XYZ(0,0,3.34))
        } else if pit != nil { placeCar(.arrival,base:door.base,insideGate:true) }
        else { position(.axis,base:door.base) }
        doorway.orientation = door.base.yaw
        doorway.position = door.center
        doorway.isEnabled = true
        veil.object.isEnabled = false; streak.object.isEnabled = false; flare.object.isEnabled = false
        courtyard.isEnabled = true
        lastWater = -10; lastRim = -10
    }
    func charge(_ t: Float, opening age: Float?, reduced: Bool, primed:Bool=false) {
        let life = age ?? -10.0
        let burst = life >= 0 && life < 0.38 ? sin(life * Float.pi / 0.38) : 0
        blink.isEnabled = burst>0.02 || primed
        if blink.isEnabled {
            blink.position = window
            blink.scale = XYZ(repeating:max(burst*25,primed ? 5.4:0))
        }
        let clock = reduced ? 0.25*t : t
        for (i,bead) in bubbles.enumerated() {
            let k = Float(i)
            let w = clock*(0.26+0.088*cos(k*4.78)) + k*0.618
            let f = w-floor(w)
            let a = 2.4*k+0.87*clock+1.73*f
            let y = 0.112+0.055*f
            let size = (1.4+0.91*cos(k*12.17))*(0.21+0.93*sin(f*Float.pi))
            let radius = sqrt(max(0.000015,0.0268*0.0268 - pow(max(y-0.146,0),2)))
            bead.position = XYZ(radius*sin(a),y,-0.102+radius*cos(a))
            bead.scale = XYZ(repeating:size)
        }
    }
    func behind(_ door: WaterDoor, elapsed: Float, now: Double, emit: XYZ, reduced: Bool, distance: Float) {
        let iris = Spring.pupil(elapsed,distance:distance)
        let size = Spring.radius(elapsed)
        let opening = size*(iris*0.925+0.037)
        let height = (door.base.foot.y+door.base.eyeHeight+0.072-door.center.y)/door.ry
        let offset = Spring.offset(elapsed,distance:distance,height:height)
        gate.object.isEnabled = iris>0.003
        if gate.object.isEnabled {
            // Keep the stencil beyond the near plane in both eyes until the actual
            // crossing. The coordinate system of the garden does not move here.
            let z = min(0.008+0.034*iris, distance-0.32)
            gate.object.position = XYZ(0,size*door.ry*offset,z)
            gate.object.scale = XYZ(door.rx*opening,door.ry*opening,1)
        }
        if elapsed > 0.267 && now-lastRim > 1.0/70 {
            spring.sample(elapsed,size:SIMD2(door.rx,door.ry),reduced:reduced,distance:distance,gazeHeight:height)
            veil.refresh(spring.s); streak.refresh(spring.paint); flare.refresh(spring.glow)
            if !veil.object.isEnabled {
                veil.object.isEnabled = true; streak.object.isEnabled = true; flare.object.isEnabled = true
            }
            lastRim = now
        }
        let active = elapsed > 0.001 && elapsed < 0.78
        beam.object.isEnabled = active && !reduced && elapsed < 0.51
        wake.object.isEnabled = active
        if active {
            braid.sample(elapsed,from:emit,to:door.center)
            beam.refresh(braid.s); wake.refresh(braid.tip)
        }
    }
    func reveal(eye: XYZ) {
        // Both parents are identity transforms. Preserve stereo and scale through the crossing.
        root.addChild(courtyard,preservingWorldTransform:true)
        if pit != nil || orbit != nil {
            pit?.cross(at:courtyard.orientation.inverse.act(eye-courtyard.position))
            orbit?.cross()
            doorway.isEnabled=false
            wrist.isEnabled=false
            beam.object.isEnabled=false
            wake.object.isEnabled=false
            return
        }
        // A newly visible graph can lag its backdrop by a display frame. Keep a
        // lit, stereo base using the actual mesh and illumination just behind it.
        // Depth is offset radially about the viewer, never from a second camera.
        // Allocate the first renderer-owned writable buffer before the
        // hand reaches the stone. This repeats pose zero, with no time change.
        assembly.perform(0,eye:nil,warming:true)
        // A frame count alone runs out too soon during a cold compile. Protect
        // both eyes until real time AND consecutive stable updates have elapsed.
        lastBridge=CACurrentMediaTime()
        bridgeUntil=lastBridge+1.55
        bridgeFrames = 28
        alignReserve()
        stoneBase.position = courtyard.orientation.inverse.act(eye-courtyard.position)*(1-depthFactor)
        stoneBase.isEnabled = true
        doorway.isEnabled = false
        wrist.isEnabled = false
        beam.object.isEnabled = false; wake.object.isEnabled = false
    }
    func workshop(book: Restoration, inspection: Study, viewer: XYZ, elapsed:Float, reduced:Bool, access:Bool) {
        let local=courtyard.orientation.inverse.act(viewer-courtyard.position)
        assembly.perform(book.fraction,eye:local)
        swatch.date(book,reduced:reduced)
        let yaw:Float = reduced ? 0:1.23*(book.fraction-1)
        sky.orientation=simd_quatf(angle:yaw,axis:up)
        studyObject.apply(book,study:inspection,clock:elapsed,reduced:reduced,access:access)
        if previousWater != book.finished {
            previousWater=book.finished
            jets.object.isEnabled=previousWater
            ripples.object.isEnabled=previousWater
            lastWater = -10
        }
    }
    var seat: XYZ { courtyard.position + courtyard.orientation.act(studyObject.path.home) }
    var sculpture: XYZ { courtyard.position + courtyard.orientation.act(studyObject.handle.position) }
    private func alignReserve() {
        reserveSky?.orientation=sky.orientation
        if let stone=reserveStone {
            stone.orientation=studyObject.handle.orientation
            stone.position=studyObject.handle.position-stone.orientation.act(studyObject.path.home)
        }
    }
    func water(eye: XYZ, time: Float, now: Double) {
        guard now-lastWater > 1.0/51 else { return }
        let v = courtyard.orientation.inverse.act(eye-courtyard.position)
        if bridgeFrames > 0 {
            stoneBase.position = v*(1-depthFactor)
            alignReserve()
            if now-lastBridge>0.084 { bridgeFrames=28 }
            lastBridge=now
            bridgeFrames=max(1,bridgeFrames-1)
            // Bound the cost on a persistently slow renderer.
            if now>bridgeUntil && (bridgeFrames==1 || now-bridgeUntil>1.5) {
                stoneBase.isEnabled = false
                bridgeFrames=0
            }
        }
        guard previousWater else { return }
        nozzle.sample(time,eye:v)
        wave.sample(time,eye:v)
        jets.refresh(nozzle.s)
        ripples.refresh(wave.s)
        lastWater = now
    }
}
