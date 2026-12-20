import Metal
import Foundation
import MetalKit
import simd

/// A CPU-side definition of the same geocentric frame as the fragment atlas.
/// +u points in the direction of travel. The visual orbit has a 1.254 radii station distance.
enum Celestial {
    static let slant:Float = -0.154
    static let depression:Float = 0.741
    static let radius:Float = 505
    static let ratio:Float = 1.254
    static let horizon:Float = asin(1/ratio)
    static let tangent:Float = sqrt(ratio*ratio-1)*radius
    static let extent:Float = 1.05
    static var centre:SIMD3<Float> { .init(0,-sin(depression),-cos(depression)) }
    static var east:SIMD3<Float> { .init(cos(slant),cos(depression)*sin(slant),-sin(depression)*sin(slant)) }
    static var north:SIMD3<Float> { simd_cross(east,centre) }
    static func direction(_ planar:SIMD2<Float>)->SIMD3<Float> {
        let theta=simd_length(planar)
        let radial=east*planar.x+north*planar.y
        return centre*cos(theta)+radial*(sin(theta)/max(theta,0.0000001))
    }
    static func intersect(_ theta:Float)->Float {
        if theta>=horizon {return tangent}
        let st=ratio*sin(theta)
        return radius*(ratio*cos(theta)-sqrt(max(0,1-st*st)))
    }
}
enum SkyBuildError: Error {case device,material,resources,render}
final class SkyPipeline: @unchecked Sendable {
    let device:any MTLDevice
    let queue:any MTLCommandQueue
    let pipe:any MTLComputePipelineState
    let tiles:[any MTLTexture]
    /// Native texture blocks for the solar compute shader. No colour-space conversion
    /// here: lookup values include geographic masks as well as reflectance channels.
    static func coast(_ root:URL,_ d:any MTLDevice)->(any MTLTexture)? {
        let fp=root.appendingPathComponent("Seas.ktx")
        guard let data=try? Data(contentsOf:fp,options:.mappedIfSafe),data.count>68,
              data.prefix(12)==Data([171,75,84,88,32,49,49,187,13,10,26,10]) else{return nil}
        func u(_ i:Int)->Int {Int(data.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:i*4,as:UInt32.self)}.littleEndian)}
        guard u(3)==0x04030201,u(4)==0,u(5)==1,u(6)==0,u(7)==37808,u(8)==6408,
              u(9)==7680,u(10)==6720,u(11)==0,u(12)==0,u(13)==1,u(14)==1 else{return nil}
        let w=u(9),h=u(10),offset=68+u(15)
        guard data.count==offset+w*h,data.withUnsafeBytes({$0.loadUnaligned(fromByteOffset:offset-4,as:UInt32.self)}).littleEndian==w*h else{return nil}
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.astc_4x4_ldr,width:w,height:h,mipmapped:false)
        desc.usage=[.shaderRead];desc.storageMode = .shared
        guard let tex=d.makeTexture(descriptor:desc) else{return nil}
        data.withUnsafeBytes { p in
            tex.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:p.baseAddress!+offset,bytesPerRow:w*4)
        }
        return tex
    }
    // 8x8 valid source texels plus right and bottom borders for bilinear filtering.
    // Each index entry either refers to an exact tile or to the native background.
    private static func shoals(_ root:URL,_ d:any MTLDevice)->[any MTLTexture]? {
        let url=root.appendingPathComponent("Shoals.plate")
        guard let b=try? Data(contentsOf:url,options:.mappedIfSafe),b.count>=32 else{return nil}
        func field(_ n:Int)->Int {Int(b.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:n*4,as:UInt32.self)}.littleEndian)}
        let pages=field(5),w=field(6),h=field(7)
        let n=32+960*840*4
        guard field(0)==0x53485241,field(1)==1,field(2)==7680,field(3)==6720,field(4)==8,
              pages>0,w==4608,h==((pages+511)/512)*9,h<=8192,b.count==n+w*h*4 else{return nil}
        func plane(_ width:Int,_ height:Int,_ start:Int,_ fmt:MTLPixelFormat)->(any MTLTexture)? {
            let info=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:fmt,width:width,height:height,mipmapped:false)
            info.storageMode = .shared;info.usage=[.shaderRead]
            guard let t=d.makeTexture(descriptor:info) else{return nil}
            b.withUnsafeBytes { ptr in
                t.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:ptr.baseAddress!+start,bytesPerRow:width*4)
            }
            return t
        }
        guard let table=plane(960,840,32,.r32Uint),let sheet=plane(w,h,n,.rgba8Unorm) else{return nil}
        return [table,sheet]
    }
    private static func emptyPage(_ d:any MTLDevice) throws->any MTLTexture {
        let info=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r32Uint,width:1,height:1,mipmapped:false)
        info.storageMode = .shared;info.usage=[.shaderRead]
        guard let t=d.makeTexture(descriptor:info) else{throw SkyBuildError.resources}
        var x:UInt32=0
        t.replace(region:MTLRegionMake2D(0,0,1,1),mipmapLevel:0,withBytes:&x,bytesPerRow:4)
        return t
    }
    init(_ root:URL) throws {
        guard let d=MTLCreateSystemDefaultDevice(),let q=d.makeCommandQueue() else {throw SkyBuildError.device}
        let src=try String(contentsOf:root.appendingPathComponent("Strata.msl"),encoding:.utf8)
        let lib=try d.makeLibrary(source:src,options:nil)
        guard let function=lib.makeFunction(name:"earth") else{throw SkyBuildError.material}
        pipe=try d.makeComputePipelineState(function:function)
        device=d;queue=q
        let importer=MTKTextureLoader(device:d)
        var loaded=[any MTLTexture]()
        var banks:[any MTLTexture]?
        for map in ["Seas.jpg","Cities.jpg","Weather.jpg","Vapour.png"] {
            if map=="Seas.jpg",let correction=Self.shoals(root,d),let tex=Self.coast(root,d) {
                loaded.append(tex);banks=correction;continue
            }
            let image=try autoreleasepool {
                try importer.newTexture(URL:root.appendingPathComponent(map),options:[
                    .origin:MTKTextureLoader.Origin.topLeft,.SRGB:false,
                    .textureStorageMode:NSNumber(value:MTLStorageMode.private.rawValue),.textureUsage:NSNumber(value:MTLTextureUsage.shaderRead.rawValue)])
            }
            loaded.append(image)
        }
        if let banks {loaded.append(contentsOf:banks)}
        else {loaded.append(try Self.emptyPage(d));loaded.append(loaded[0])}
        tiles=loaded
    }
    func encode(_ target:any MTLTexture,on command:any MTLCommandBuffer,time:SIMD4<Float>,rows:Int?=nil) throws {
        guard let e=command.makeComputeCommandEncoder() else {throw SkyBuildError.render}
        e.label="Arc 07 · 地球散射"
        e.setComputePipelineState(pipe)
        e.setTexture(target,index:0)
        for (i,t) in tiles.enumerated(){ e.setTexture(t,index:i+1) }
        var time=time
        e.setBytes(&time,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
        e.dispatchThreads(.init(width:target.width,height:rows ?? target.height,depth:1),threadsPerThreadgroup:.init(width:16,height:8,depth:1))
        e.endEncoding()
    }
}
