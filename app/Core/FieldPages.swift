import Foundation
import Compression

/// Lossless, independently indexed shadow samples. Read packed bytes before
/// entering the scene, keeping transport during a grip independent of disk I/O.
struct FieldPages:Sendable {
    enum Issue:Error {case input,frame,archive}
    let width:Int, height:Int, count:Int
    private let content:Data
    private let slices:[Range<Int>]
    private let encoded:Bool
    static let tag:UInt32=0x464D3139
    init(_ url:URL,bench:Bool) throws {
        let data=try Data(contentsOf:url,options:.uncached)
        guard data.count>=16 else {throw Issue.input}
        let head=data.withUnsafeBytes {bytes in
            (0..<4).map {Int(bytes.loadUnaligned(fromByteOffset:$0*4,as:UInt32.self))}
        }
        let compressed=head[0]==Int(Self.tag)
        let n=head[3],w=head[1],h=head[2]
        guard (compressed || head[0]==0x53543032),n==(bench ? 21:62),
              (bench ? [[1248,1248]]:[[960,1440],[1440,2160]]).contains([w,h]) else {throw Issue.input}
        var pages=[Range<Int>]()
        var position=16
        for _ in 0..<n {
            let length:Int
            if compressed {
                guard position+4<=data.count else {throw Issue.archive}
                length=data.withUnsafeBytes {Int($0.loadUnaligned(fromByteOffset:position,as:UInt32.self))}
                position+=4
            } else {length=w*h}
            guard length>0,length<w*h+65537,position+length<=data.count else {throw Issue.frame}
            pages.append(position..<(position+length))
            position+=length
        }
        guard position==data.count else {throw Issue.input}
        width=w;height=h;count=n;content=data;encoded=compressed;slices=pages
    }
    func read(_ i:Int, into destination:UnsafeMutableRawPointer)->Bool {
        guard slices.indices.contains(i) else {return false}
        return content.withUnsafeBytes { raw in
            guard let first=raw.baseAddress else {return false}
            let range=slices[i]
            let p=first.advanced(by:range.lowerBound)
            let size=width*height
            if !encoded {destination.copyMemory(from:p,byteCount:size);return true}
            return compression_decode_buffer(destination.assumingMemoryBound(to:UInt8.self),size,p.assumingMemoryBound(to:UInt8.self),range.count,nil,COMPRESSION_LZFSE)==size
        }
    }
}
