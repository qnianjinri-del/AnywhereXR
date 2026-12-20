import Foundation
import Metal
import simd
@main enum CheckCharts {
    static func main() throws {
        let pipeline=try PitChartGPU()
        let walls=PitTraces.panels()
        precondition(walls.valid() && walls.count==24 && walls.indices.count==36)
        for i in stride(from:0,to:24,by:4) {
            let a=walls.vertices[i].p,b=walls.vertices[i+1].p,c=walls.vertices[i+2].p
            precondition(simd_dot(simd_cross(b-a,c-a),a)<0)
        }
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:PitChartGPU.w,height:PitChartGPU.h,mipmapped:true)
        desc.usage=[.shaderRead,.shaderWrite];desc.storageMode = .shared
        let tex=pipeline.device.makeTexture(descriptor:desc)!
        var meter=PitTraces(),run=PitRun()
        let line=PitChartGPU.w*4
        var result=[UInt8](repeating:0,count:line*PitChartGPU.h)
        var passes=0,measure=[Double]()
        func tick(_ frame:Int,force:Bool=false) {
            if !meter.sample(run,now:Double(frame)/90,force:force){return}
            let cmd=pipeline.queue.makeCommandBuffer()!
            precondition(pipeline.encode(meter,to:tex,on:cmd))
            cmd.commit(); cmd.waitUntilCompleted()
            precondition(cmd.status == .completed)
            measure.append(1000*(cmd.gpuEndTime-cmd.gpuStartTime))
            result.withUnsafeMutableBytes{tex.getBytes($0.baseAddress!,bytesPerRow:line,from:MTLRegionMake2D(0,0,PitChartGPU.w,PitChartGPU.h),mipmapLevel:0)}
            for r in 0..<8 {
                var n=0
                for i in 0..<20 {
                    let k=Int(round(1159+(12+Double(i)*19)*368/389))
                    let y=18+17+94*r+18
                    let off=y*line+k*4
                    precondition(result[off+3]==255)
                    if result[off]>150 || result[off+1]>155 {n+=1}
                    passes+=1
                }
                precondition(n==Int((meter.bands[r]*20).rounded()))
            }
            precondition(result[75*line+740*4+3] == (meter.power.last!.w>0 ? 255:0))
            precondition(result[610*line+554*4+3] == (meter.assembly.last!.w>0 ? 255:0))
        }
        tick(0,force:true)
        for i in 1...1980 {
            if i==27 || i==315 || i==961 { run.button() }
            if i==884 {run.requestSeat()}
            run.update(1.0/90,held:i>1240 && i<1630,exposure:0,swipe:i==950)
            tick(i)
        }
        precondition(run.running && meter.bands.allSatisfy{$0==1} && meter.power.map(\.y).max()!>0.9)
        measure.sort()
        print("PASS",passes,"channels on",measure.count,"updates; median/p95 ms",measure[measure.count/2],measure[measure.count*19/20])
    }
}
