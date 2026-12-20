import Foundation
import RealityKit
import simd

/// Hand-scale LRO globe. Lighting is anchored to the station. Transport only two vectors
/// per frame, and evaluate local relief in a fragment shader at native texture resolution.
@available(visionOS 27.0,macOS 27.0,*)
enum Lunation {
    static func graph() throws -> ShaderGraph {
        let lib=ShaderGraph.NodeLibrary(version:.default)
        let g=try ShaderGraph(named:"Lunation",inputs:[
            .init(name:"Relief",type:.texture), .init(name:"Highlands",type:.texture),
            .init(name:"Sun",type:.float3),.init(name:"Earth",type:.float3)],
            outputs:[.init(name:"surface",type:.surfaceShader)],nodeLibrary:lib)
        func node(_ kind:String,_ label:String) throws -> String {
            let key="ND_"+kind
            guard let spec=lib.definition(named:key) else {throw StageFault.art(key)}
            return try g.addNode(.init(name:label,data:.definition(spec)))
        }
        func wire(_ origin:String,_ dest:String,_ key:String,_ output:String?=nil) throws {
            try g.connect(origin,outputPort:output,to:dest,inputPort:key)
        }
        func op(_ kind:String,_ name:String,_ a:String,_ b:String) throws -> String {
            let u=try node(kind,name)
            try wire(a,u,"in1");try wire(b,u,"in2")
            return u
        }
        func unary(_ kind:String,_ name:String,_ x:String) throws -> String {
            let u=try node(kind,name)
            try wire(x,u,"in")
            return u
        }
        func f(_ x:Float)throws->String {try g.addConstant(.float(x))}
        func v(_ x:XYZ)throws->String {try g.addConstant(.float3(x))}
        func color(_ n:String,_ x:XYZ)throws->String {try unary("convert_vector3_color3",n,v(x))}
        let uv=try node("texcoord_vector2","LongitudeLatitude")
        func image(_ label:String,_ arg:String)throws->String {
            let n=try node("image_color3",label)
            try wire(g.arguments.name,n,"file",arg)
            try wire(uv,n,"texcoord")
            return n
        }
        let highlands=try image("Irradiance","Highlands")
        let encoded=try unary("convert_color3_vector3","LOLA",image("HeightNormals","Relief"))
        let normal=try unary("normalize_vector3","Slope",op("subtract_vector3","Signed",encoded,v(XYZ(repeating:0.5))))
        let geo=try node("position_vector3","Model")
        try wire(g.addConstant(.string("object")),geo,"space")
        let radial=try unary("normalize_vector3","Radial",geo)
        func incidence(_ arg:String,_ from:String,_ label:String) throws -> String {
            let p=try node("dotproduct_vector3",label)
            try wire(from,p,"in1")
            try wire(g.arguments.name,p,"in2",arg)
            return p
        }
        let altitude=try incidence("Sun",radial,"SolarElevation")
        let border=try unary("smoothstep_float","Penumbra",altitude)
        try wire(f(-0.116),border,"low");try wire(f(0.102),border,"high")
        let faces=try op("max_float","Highlights",f(0),incidence("Sun",normal,"Crater"))
        let direct=try op("multiply_float","Surface",border,faces)
        let moonlight=try op("multiply_color3FA","Key",color("Warm",XYZ(1.285,1.158,1.027)),direct)
        let blue=try op("max_float","Earthward",f(0),incidence("Earth",normal,"Rim"))
        let earth=try op("multiply_color3FA","Fill",color("Blue",XYZ(0.097,0.223,0.42)),blue)
        let ambient=try color("Starlight",XYZ(0.045,0.061,0.105))
        let light=try op("add_color3","Light",op("add_color3","Shadow",ambient,earth),moonlight)
        let rgb=try op("multiply_color3","Regolith",light,highlands)
        let surface=try node("realitykit_unlit_surfaceshader","Globe")
        try wire(rgb,surface,"color")
        try wire(g.addConstant(.bool(false)),surface,"applyPostProcessToneMap")
        try wire(surface,g.results.name,"surface")
        guard g.validate() else{throw StageFault.art("Moon graph")}
        return g
    }

    @MainActor static func make(_ halo:MaterialParameters.Texture,_ slope:MaterialParameters.Texture) async throws -> ShaderGraphMaterial {
        func descriptor() throws -> sending ShaderGraphMaterial.Program.Descriptor {
            let inputs:[String:MaterialParameters.Value]=[
                "Highlands":.texture(halo),"Relief":.texture(slope),
                "Sun":.simd3Float(simd_normalize(XYZ(-0.82,0.52,0.456))),
                "Earth":.simd3Float(simd_normalize(XYZ(0.88,-0.58,-0.31)))]
            return try ShaderGraphMaterial.Program.Descriptor(inferredFrom:graph(),inputValues:inputs)
        }
        let program=try await ShaderGraphMaterial.Program(descriptor:descriptor())
        return ShaderGraphMaterial(program:program)
    }
}
