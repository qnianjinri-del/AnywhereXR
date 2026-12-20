import Foundation
import Compression
@main enum Distill {
    static func main() throws {
        let src=URL(fileURLWithPath:CommandLine.arguments[1])
        let dst=URL(fileURLWithPath:CommandLine.arguments[2])
        let bench=src.lastPathComponent=="PowerUnit.field"
        let input=try FieldPages(src,bench:bench)
        let size=input.width*input.height
        let capacity=size+65536
        let raw=UnsafeMutablePointer<UInt8>.allocate(capacity:size)
        let work=UnsafeMutablePointer<UInt8>.allocate(capacity:capacity)
        defer{raw.deallocate();work.deallocate()}
        var packed=Data()
        func number(_ x:UInt32) {
            var v=x.littleEndian
            Swift.withUnsafeBytes(of:&v) {packed.append(contentsOf:$0)}
        }
        number(FieldPages.tag);number(UInt32(input.width));number(UInt32(input.height));number(UInt32(input.count))
        for i in 0..<input.count {
            guard input.read(i,into:raw) else {throw FieldPages.Issue.input}
            let n=compression_encode_buffer(work,capacity,raw,size,nil,COMPRESSION_LZFSE)
            guard n>0 else {throw FieldPages.Issue.frame}
            number(UInt32(n));packed.append(work,count:n)
        }
        let tmp=dst.appendingPathExtension("working")
        try packed.write(to:tmp,options:.atomic)
        let check=try FieldPages(tmp,bench:bench)
        for frame in 0..<check.count {
            guard input.read(frame,into:raw),check.read(frame,into:work),memcmp(work,raw,size)==0 else {
                throw FieldPages.Issue.archive
            }
        }
        try packed.write(to:dst,options:.atomic)
        try FileManager.default.removeItem(at:tmp)
        print("Verified",check.count,"pages,",size*check.count,"=>",packed.count,"bytes")
    }
}
