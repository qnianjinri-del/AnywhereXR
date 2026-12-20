import Foundation
import RealityKit
import Metal

/// Offline 4x4 ASTC blocks with a complete, linear-light mip chain. The original
/// image travels with the scene for platforms that cannot use this GPU format.
/// This loader only accepts the single-layer color profile authored for the pit.
enum MipChain {
    struct Packed:Sendable {
        let w:Int,h:Int
        let levels:[(Data,Int)]
        init(_ url:URL) throws {
            let d=try Data(contentsOf:url,options:.mappedIfSafe)
            guard d.count>76,d.prefix(12)==Data([171,75,84,88,32,49,49,187,13,10,26,10]) else {throw Fault.header}
            func word(_ offset:Int)->Int {
                Int(d.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:offset,as:UInt32.self)}.littleEndian)
            }
            guard word(12)==0x04030201,word(16)==0,word(20)==1,word(24)==0,
                  word(28)==37808 || word(28)==37840,word(32)==6408,
                  word(44)==0,word(48)==0,word(52)==1 else {throw Fault.header}
            let x=word(36),y=word(40),count=word(56)
            guard (32...8192).contains(x),(32...8192).contains(y),
                  count == (Int.bitWidth-max(x,y).leadingZeroBitCount) else {throw Fault.dimensions}
            var offset=64+word(60)
            var surfaces=[(Data,Int)]()
            for i in 0..<count {
                let dx=(max(1,x>>i)+3)/4,dy=(max(1,y>>i)+3)/4
                let size=dx*16*dy
                guard offset+4+size<=d.count,word(offset)==size else {throw Fault.mip}
                offset+=4
                surfaces.append((d.subdata(in:offset..<(offset+size)),dx*16))
                offset+=size
            }
            guard offset==d.count else {throw Fault.mip}
            levels=surfaces;w=x;h=y
        }
    }
    enum Fault:Error {case header,dimensions,mip}
    @MainActor static func load(_ url:URL) async throws ->TextureResource {
        let m=try await Task.detached(priority:.userInitiated){try Packed(url)}.value
        let mipmaps:[TextureResource.Contents.MipmapLevel]=m.levels.map {
            .mip(data:$0.0,bytesPerRow:$0.1)
        }
        return try await TextureResource(dimensions:.dimensions(width:m.w,height:m.h),
                    format:.raw(pixelFormat:.astc_4x4_srgb),contents:.init(mipmapLevels:mipmaps))
    }
}
