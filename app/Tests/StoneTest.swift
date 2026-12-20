import Foundation
import simd
import Metal

extension Truth {
    static func rigid(_ art: URL) throws {
        let book = try Reassembly(art)
        let stone = try StoneRoute(art)
        precondition(book.parts.count == 1294 && book.pages.count == 11)
        precondition(simd_distance(stone.home,stone.raised(1).p)<1e-5)
        precondition(simd_distance(stone.at(100).p,XYZ(-4.395461,0.4222213,-3.130167))<1e-4)
        var before = stone.raised(0)
        for n in 1...600 {
            let p=stone.raised(Float(n)/600)
            precondition(finite3(p.p) && simd_distance(before.p,p.p)<0.027 && abs(p.r.length-1)<0.00001)
            before=p
        }
        var table = [simd_float4x4]()
        let metal = try StoneMetal()
        var data=[(StoneMetal.Page,Surface,[UInt16],any MTLBuffer)]()
        var approx=0, none=0, world=0, measured=0
        var sampled = Set<UInt16>()
        var dist=Float(0)
        for section in book.pages {
            let url=art.appendingPathComponent(section.name+".wtr")
            let file=try ArchiveMesh(url:url)
            let surface=file.unpack()
            let ids=book.binding[section.name]!
            precondition(surface.count == section.count && surface.indices.count == 3*section.triangles)
            for i in stride(from:0,to:surface.indices.count,by:3) {
                let j=ids[Int(surface.indices[i])]
                precondition(ids[Int(surface.indices[i+1])]==j && ids[Int(surface.indices[i+2])]==j)
            }
            sampled.formUnion(ids)
            let page=try metal.page(file,ids)
            let output=metal.device.makeBuffer(length:page.count*MemoryLayout<FlyingVertex>.stride,options:.storageModeShared)!
            data.append((page,surface,ids,output))
            world+=section.count
        }
        precondition(sampled.count==book.parts.count+1)
        for k in 0...448 {
            let t=Float(k)/448
            book.write(&table,fraction:t,viewer:nil)
            for j in book.parts.indices {
                let m=table[j+1]
                precondition(finite3(m.point))
                let len=simd_length(m.columns.0)
                if len<0.0001 { none+=1 }
                if len>0.99999 {
                    precondition(abs(simd_determinant(m)-1)<0.00003)
                    approx+=1
                }
                if k==448 { precondition(m==matrix_identity_float4x4) }
            }
        }
        // Bound both eyes against each part's posed, oriented box. The
        // comparison runs on the real bind mesh at quarters of a film frame.
        let count=book.parts.count+1
        var low=[XYZ](repeating:XYZ(repeating:200),count:count)
        var high=[XYZ](repeating:XYZ(repeating:-200),count:count)
        for (_,surface,ids,_) in data {
            for j in ids.indices {
                let n=Int(ids[j]),p=surface.vertices[j].p
                low[n]=simd_min(low[n],p)
                high[n]=simd_max(high[n],p)
            }
        }
        for stance in [Vantage.axis, .quarry] {
            let mid=stance.eye+up*1.62
            let side=stance.bearing.inverse.act(XYZ(0.034,0,0))
            var closest:Float=500
            for k in 0...448 {
                let t=Float(k)/448
                book.write(&table,fraction:t,viewer:mid)
                for j in 1..<count {
                    let m=table[j],x=XYZ(m.columns.0.x,m.columns.0.y,m.columns.0.z)
                    let length=simd_length(x)
                    if length<0.001 { continue }
                    let y=XYZ(m.columns.1.x,m.columns.1.y,m.columns.1.z)
                    let z=XYZ(m.columns.2.x,m.columns.2.y,m.columns.2.z)
                    let midPoint=0.5*(low[j]+high[j])
                    let c=m*SIMD4(midPoint,1)
                    let relative=mid-XYZ(c.x,c.y,c.z)
                    if simd_length(relative)>book.parts[j-1].radius+12 { continue }
                    let extent=(high[j]-low[j])*(length*0.5)
                    for sign:Float in [-1,1] {
                        let to=(relative+sign*side)/length
                        let point=XYZ(simd_dot(x,to),simd_dot(y,to),simd_dot(z,to))
                        let excess=simd_max(abs(point)-extent,XYZ.zero)
                        closest=min(closest,simd_length(excess))
                    }
                }
            }
            print("Closest moving box, sampled binocular separation",stance.rawValue,closest,"m")
            precondition(closest>0.55)
        }
        let times:[Float] = [0.00,0.091,0.18,0.31,0.48,0.63,0.73,0.86,0.95,1.0,0.43,0,1]
        var millis=[Double]()
        for t in times {
            book.write(&table,fraction:t,viewer:XYZ(0,1.62,17.6))
            let cmd = metal.queue.makeCommandBuffer()!
            let x = cmd.makeComputeCommandEncoder()!
            let palette = metal.palette(table)!
            for (l,_,_,o) in data { metal.transform(l,to:o,poses:palette,encoder:x) }
            x.endEncoding()
            cmd.commit();cmd.waitUntilCompleted()
            precondition(cmd.status == .completed)
            millis.append((cmd.gpuEndTime-cmd.gpuStartTime)*1000)
            for (entry,surface,ids,o) in data {
                let dst=o.contents().assumingMemoryBound(to:FlyingVertex.self)
                let normals=entry.normals.contents().assumingMemoryBound(to:SIMD4<Int8>.self)
                for j in 0..<entry.count {
                    let v=surface.vertices[j]
                    let u=dst[j].vertex
                    let p=table[Int(ids[j])]*SIMD4(v.p,1)
                    let error=simd_distance(u.p,XYZ(p.x,p.y,p.z))
                    precondition(error<0.00002 && u.u==v.u && u.v==v.v)
                    let fill=FlyingVertex.weight(v.p,u.p,normals[j],table[Int(ids[j])])
                    precondition(abs(fill-Float(dst[j].sky))<0.00054 && dst[j].padding==0.5)
                    if t==1 { precondition(v.p==u.p && dst[j].sky==0) }
                    dist=max(dist,error)
                }
                measured+=entry.count
            }
        }
        print("Installation",book.parts.count,"rigid parts + 1 first stone",book.pages.count,"atlases",world,"vertices")
        print("Quarter frames, no visibility or endpoint violations",approx,"rigid samples",none,"off")
        print("Mac Metal transport only ms median",millis.sorted()[times.count/2],"vertices checked",measured,"max error m",dist)
    }
}
