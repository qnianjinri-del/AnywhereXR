import Foundation
import RealityKit
import Metal

/// All pattern coordinates are metric and belong to the actual model. The change
/// from silver to colour travels from the west pier to the roofs and tree canopy.
/// No image-space blend, portal-sized screen or camera-dependent colour filter.
@available(macOS 27.0, visionOS 27.0, *)
enum Granite {
    static func graph(leaf: Bool,floor:Bool=false,flying:Bool=false,bed:Bool=false) throws -> ShaderGraph {
        let lib=ShaderGraph.NodeLibrary(version:.default)
        let g=try ShaderGraph(named:leaf ? "GardenCanopy":(bed ? "Cradle":(floor ? "StoneCourt":(flying ? "FlyingMasonry":"GardenStone"))),inputs:[
            .init(name:"Illumination",type:.texture), .init(name:"FirstLight",type:.texture),
            .init(name:"Veins",type:.texture), .init(name:"Season",type:.float4)
        ] + (floor ? [.init(name:"Contact",type:.texture)]:[]),outputs:[.init(name:"surface",type:.surfaceShader)],nodeLibrary:lib)
        func node(_ key: String, _ label: String) throws -> String {
            guard let def=lib.definition(named:key) else { throw StageFault.art(key) }
            return try g.addNode(.init(name:label,data:.definition(def)))
        }
        func wire(_ from:String,_ to:String,_ input:String,_ output:String?=nil) throws {
            try g.connect(from,outputPort:output,to:to,inputPort:input)
        }
        func f(_ n: Float) throws -> String { try g.addConstant(.float(n)) }
        func one(_ type:String,_ label:String,_ a:String) throws -> String {
            let h=try node("ND_"+type,label)
            try wire(a,h,"in")
            return h
        }
        func op(_ type:String,_ label:String,_ a:String,_ b:String) throws -> String {
            let h=try node("ND_"+type,label)
            try wire(a,h,"in1");try wire(b,h,"in2")
            return h
        }
        func mix(_ name:String,_ b:String,_ a:String,_ weight:String) throws -> String {
            let n=try node("ND_mix_color3",name)
            try wire(b,n,"bg");try wire(a,n,"fg");try wire(weight,n,"mix")
            return n
        }
        func part(_ i:Int,_ label:String) throws -> String {
            let h=try node("ND_extract_vector4",label)
            try wire(g.arguments.name,h,"in","Season")
            try wire(g.addConstant(.int(Int32(i))),h,"index")
            return h
        }
        let mineral=try part(0,"Shift")
        let wave=try part(1,"Bloom")
        let rawTime=try part(2,"Calendar")
        let time=try op("max_float","Meridian",rawTime,f(0))
        let poreOrLift=try part(3,"PoreContrast")
        let depth = bed ? try f(1.95):poreOrLift
        let uv=try node("ND_texcoord_vector2","Mapped")
        let atlas=try node(leaf ? "ND_image_color4":"ND_image_color3","Atlas")
        try wire(g.arguments.name,atlas,"file","Illumination")
        try wire(uv,atlas,"texcoord")
        let baked = leaf ? try one("convert_color4_color3","Foliage",atlas) : atlas
        let older=try node("ND_image_color3","Ruins")
        try wire(g.arguments.name,older,"file","FirstLight");try wire(uv,older,"texcoord")
        let stone=try mix("Stone",older,baked,mineral)
        let local=try node("ND_position_vector3","Local")
        try wire(g.addConstant(.string("object")),local,"space")
        func plane(_ title:String,_ ax:SIMD3<Float>) throws -> String {
            try op("dotproduct_vector3",title,local,g.addConstant(.float3(ax)))
        }
        let s=try plane("Along",SIMD3(0.435,-0.193,0.124))
        let t=try plane("Across",SIMD3(-0.127,0.33,0.382))
        let st=try op("combine2_vector2","StoneAxis",s,t)
        let vein=try node("ND_image_float","Grain")
        try wire(g.arguments.name,vein,"file","Veins")
        try wire(st,vein,"texcoord")
        let wrap=try g.addConstant(.string("periodic"))
        try wire(wrap,vein,"uaddressmode");try wire(wrap,vein,"vaddressmode")
        try wire(f(0.5),vein,"default")
        let relief=try op("subtract_float","Relief",vein,f(0.5))
        let sculpted=try op("add_float","Depth",f(1),op("multiply_float","Pores",relief,depth))
        // Two moving bands of sunlight. They vanish when time is still at either end.
        let phase=try op("add_float","Zenith",plane("Lightway",SIMD3(0.34,0.24,-0.21)),
                         op("multiply_float","SunPath",time,f(13.42)))
        let arc=try one("sin_float","Height",op("multiply_float","Lap",time,f(Float.pi)))
        let ray=try op("multiply_float","Shine",one("sin_float","Sun",phase),arc)
        let pulse=try op("add_float","Strata",f(1),op("multiply_float","SkyLight",ray,f(0.24)))
        var strength=try op("multiply_float","Incidence",pulse,sculpted)
        if floor {
            // Thirty-two world-space irradiance fields across the lift. Two adjacent
            // fields blend in the light, independently of the moving geometry.
            let input = bed ? poreOrLift:try one("absval_float","Phase",rawTime)
            let rate=try op("multiply_float","Interval",input,f(bed ? 48:56))
            let step=try op("min_float","Stop",rate,f(30.99999))
            let first=try one("floor_float","Moment",step)
            let second=try op("add_float","Next",first,f(1))
            let ratio=try op("subtract_float","Fraction",step,first)
            func restrict(_ value:String,_ label:String) throws -> String {
                let c=try one("clamp_float",label,value)
                try wire(f(0.008),c,"low");try wire(f(0.992),c,"high")
                return c
            }
            let ax:Float=bed ? 0.125:1/40.96
            let az:Float=bed ? 0.125:1/20.48
            let a=try restrict(op("add_float","East",plane("CourtX",XYZ(ax,0,0)),f(bed ? 9.25/8:0.5)),"WindowX")
            let b=try restrict(op("add_float","South",plane("CourtZ",XYZ(0,0,az)),f(bed ? 8.75/8:0)),"WindowZ")
            func turn(_ cell:String,_ label:String) throws -> String {
                let row=try one("floor_float",label+"Row",op("multiply_float",label+"Page",cell,f(0.25)))
                let column=try op("subtract_float",label+"Column",cell,op("multiply_float",label+"Origin",row,f(4)))
                let u=try op("multiply_float",label+"U",op("add_float",label+"X",column,a),f(0.25))
                let v=try op("multiply_float",label+"V",op("add_float",label+"Z",row,b),f(0.125))
                let flipped=try op("subtract_float",label+"Basis",f(1),v)
                let tex=try op("combine2_vector2",label+"UV",u,flipped)
                let term=try node("ND_image_float",label+"Occlusion")
                try wire(g.arguments.name,term,"file","Contact");try wire(tex,term,"texcoord")
                try wire(f(1),term,"default")
                return term
            }
            let shade=try node("ND_mix_float","Shade")
            try wire(turn(first,"First"),shade,"bg");try wire(turn(second,"Second"),shade,"fg")
            try wire(ratio,shade,"mix")
            var light=shade
            if bed {
                let y=try plane("WaterLevel",XYZ(0,1,0))
                let raised=try one("smoothstep_float","AboveBed",y)
                try wire(f(-0.29),raised,"low");try wire(f(0.18),raised,"high")
                let receiver=try node("ND_mix_float","Receiver")
                try wire(shade,receiver,"bg");try wire(f(1),receiver,"fg");try wire(raised,receiver,"mix")
                light=receiver
            }
            strength=try op("multiply_float","Shadow",strength,light)
        }
        var real=try op("multiply_color3FA","Fusion",stone,strength)
        if flying {
            // Sky energy on the travelling parts, zero in their sockets. Baked
            // crevice shadows otherwise turn the exposed rear faces nearly black.
            let set=try node("ND_texcoord_vector2","Travel")
            try wire(g.addConstant(.int(1)),set,"index")
            let weight=try one("extract_vector2","SkyEnergy",set)
            try wire(g.addConstant(.int(0)),weight,"index")
            let gray=try one("convert_vector3_color3","Daylight",g.addConstant(.float3(SIMD3(0.375,0.392,0.410))))
            let height=try plane("AbovePaving",SIMD3(0,1,0))
            let clearance=try one("smoothstep_float","Detach",height)
            try wire(f(0.52),clearance,"low");try wire(f(3.2),clearance,"high")
            let bounce=try op("add_float","Bounce",f(0.135),op("multiply_float","Gain",clearance,f(0.685)))
            let power=try op("multiply_float","Energy",weight,bounce)
            let irradiance=try op("multiply_color3FA","FilteredSun",gray,sculpted)
            real=try mix("Air",real,irradiance,power)
        }
        let gray=try one("luminance_color3","Silver",real)
        let center=try op("add_vector3","Origin",local,g.addConstant(.float3(SIMD3(3.6254,-4.28,6.5934))))
        let radius=try one("magnitude_vector3","Radius",center)
        let delay=try op("multiply_float","Front",radius,f(0.027))
        let limited=try op("min_float","Outer",delay,f(0.74))
        let clock=try op("subtract_float","Clock",wave,limited)
        let scale=try one("smoothstep_float","Saturation",clock)
        try wire(f(0),scale,"low");try wire(f(0.26),scale,"high")
        let final=try mix("Return",gray,real,scale)
        let color=try node("ND_realitykit_unlit_surfaceshader","Surface")
        if leaf {
            let alpha=try one("extract_color4","Profile",atlas)
            try wire(g.addConstant(.int(3)),alpha,"index")
            try wire(alpha,color,"opacity")
            try wire(f(0.325),color,"opacityThreshold")
        }
        try wire(final,color,"color")
        try wire(g.addConstant(.bool(false)),color,"applyPostProcessToneMap")
        try wire(color,g.results.name,"surface")
        guard g.validate() else { throw StageFault.art("Season") }
        return g
    }
    @MainActor static func make(_ first:MaterialParameters.Texture,_ prior:MaterialParameters.Texture,
                     _ face:TextureResource,leaf:Bool,contact:TextureResource?,flying:Bool,bed:Bool) async throws -> ShaderGraphMaterial {
        func makeDescriptor() throws -> sending ShaderGraphMaterial.Program.Descriptor {
            let desc=MTLSamplerDescriptor()
            desc.minFilter = .linear;desc.magFilter = .linear;desc.mipFilter = .linear
            desc.maxAnisotropy=8
            desc.sAddressMode = .repeat;desc.tAddressMode = .repeat
            let pores=MaterialParameters.Texture(face,sampler:.init(desc))
            var inputs:[String:MaterialParameters.Value]=[
                "Illumination":.texture(first),"FirstLight":.texture(prior),"Veins":.texture(pores),"Season":.simd4Float(SIMD4<Float>(0,0,0,1))]
            if let contact {
                desc.sAddressMode = .clampToEdge;desc.tAddressMode = .clampToEdge
                desc.mipFilter = .notMipmapped
                inputs["Contact"] = .texture(.init(contact,sampler:.init(desc)))
            }
            return try ShaderGraphMaterial.Program.Descriptor(inferredFrom:graph(leaf:leaf,floor:contact != nil,flying:flying,bed:bed),inputValues:inputs)
        }
        let d=try makeDescriptor()
        let program=try await ShaderGraphMaterial.Program(descriptor:d)
        var m=ShaderGraphMaterial(program:program)
        m.faceCulling = .none
        return m
    }
}
