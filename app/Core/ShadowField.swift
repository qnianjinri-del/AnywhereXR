import Foundation
import simd
import Metal

/// Two controls drive 62 receiver samples. The V6 stand has another 21.
/// The field has no geometry, colour images, viewpoint, or motion independent
/// of the car. Pixels simply store the fraction of incident light occluded.
/// File pages are fetched off-thread, including all Metal uploads.
final class ShadowField: @unchecked Sendable {
    let count:Int
    let w:Int,h:Int
    var stride:Int { w*h }
    let device:any MTLDevice
    let queue:any MTLCommandQueue
    let pipeline:any MTLComputePipelineState
    private let source:FieldPages
    /// At most four individual pages persist between commands. A command
    /// retains the immutable buffers it needs even if another view is requested.
    struct Sample {
        let first:any MTLBuffer
        let second:any MTLBuffer
        let fraction:Float
    }
    private let mutex=NSLock()
    private var pages=[Int:any MTLBuffer]()
    private var target=0, direction=1
    private var working=false
    private let reader=DispatchQueue(label:"Anywhere.Shadow.Lookahead",qos:.userInitiated)
    private func loadPage(_ i:Int)->(any MTLBuffer)? {
        guard 0<=i, i<count else {return nil}
        guard let page=device.makeBuffer(length:stride,options:.storageModeShared),
              source.read(i,into:page.contents()) else {return nil}
        return page
    }
    // Controls can change sign during a service operation or jump on reset.
    // Reevaluate the window after each IO instead of queuing obsolete reads.
    private func plan()->[Int] {
        let a=target
        let keys=direction>0 ? [a,a+1,a+2,a+3]:[a+1,a,a-1,a-2]
        return keys.filter{(0..<count).contains($0)}
    }
    private func fill() {
        while true {
            mutex.lock()
            let order=plan()
            guard let missing=order.first(where:{pages[$0]==nil}) else {
                working=false;mutex.unlock()
                return
            }
            mutex.unlock()
            let loaded=loadPage(missing)
            mutex.lock()
            guard let loaded else { working=false;mutex.unlock();return }
            let wanted=plan()
            if wanted.contains(missing) {
                pages=pages.filter{wanted.contains($0.key)}
                pages[missing]=loaded
            }
            mutex.unlock()
        }
    }
    /// Nonblocking on the frame loop. The last valid texture stays visible
    /// when an external disk stalls. Retry on the next tick even after a pause.
    func sample(_ time:Float)->Sample? {
        guard time.isFinite else {return nil}
        let tick=min(Float(count-1),max(0,time))
        let i=min(count-2,Int(tick))
        mutex.lock()
        if target != i {direction=i>target ? 1:-1;target=i}
        let first=pages[i],second=pages[i+1]
        let request = !working && plan().contains(where:{pages[$0]==nil})
        if request {working=true}
        mutex.unlock()
        if request {reader.async{[weak self] in self?.fill()}}
        if let first,let second {return Sample(first:first,second:second,fraction:tick-Float(i))}
        return nil
    }
    var resident:Int {
        mutex.lock(); defer{mutex.unlock()}
        return pages.count
    }
    static let shader="""
    #include <metal_stdlib>
    using namespace metal;
    kernel void receiver(device const uchar *maps [[buffer(0)]],
                         constant float &t [[buffer(1)]],
                         device const uchar *next [[buffer(2)]],
                         texture2d<half, access::write> field [[texture(0)]],
                         uint2 p [[thread_position_in_grid]]) {
        const uint nx = field.get_width();
        const uint ny = field.get_height();
        if (p.x>=nx || p.y>=ny) return;
        uint a = p.y*nx+p.x;
        half opacity = mix(half(maps[a]),half(next[a]),half(t)) * (1.0h/255.0h);
        // Increase contact occlusion at shallow angles without clipping deep shadows.
        half occlusion=opacity*(1.0h+.52h*(1.0h-opacity));
        field.write(half4(.002h,.005h,.011h,occlusion),p);
    }
    """
    enum Fault:Error { case input,device,pipeline }
    init(_ url:URL, bench:Bool=false) throws {
        let source=try FieldPages(url,bench:bench)
        count=source.count
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue()
        else {throw Fault.device}
        self.w=source.width
        self.h=source.height
        self.source=source
        self.device=device
        self.queue=queue
        let lib=try device.makeLibrary(source:Self.shader,options:nil)
        guard let f=lib.makeFunction(name:"receiver") else {throw Fault.pipeline}
        pipeline=try device.makeComputePipelineState(function:f)
        // This initializer runs on a worker. Warm the first two pairs.
        for i in 0...2 {
            guard let b=loadPage(i) else {throw Fault.device}
            pages[i]=b
        }
    }
    static func key(_ wheel:Float,_ car:Float)->Float {
        if !car.isFinite || !wheel.isFinite{return 0}
        if wheel<1 { return max(0,wheel)*16 }
        return 16+(1-min(1,max(0,car)))*45
    }
    func encode(_ sample:Sample,to target:any MTLTexture,on list:any MTLCommandBuffer)->Bool {
        guard target.width==w,target.height==h, sample.first.length==stride,sample.second.length==stride,
              let enc=list.makeComputeCommandEncoder() else {return false}
        enc.setComputePipelineState(pipeline)
        enc.setBuffer(sample.first,offset:0,index:0)
        enc.setBuffer(sample.second,offset:0,index:2)
        var t=sample.fraction
        enc.setBytes(&t,length:MemoryLayout<Float>.stride,index:1)
        enc.setTexture(target,index:0)
        let n=min(32,pipeline.threadExecutionWidth)
        let m=max(1,min(8,pipeline.maxTotalThreadsPerThreadgroup/n))
        enc.dispatchThreadgroups(.init(width:(w+n-1)/n,height:(h+m-1)/m,depth:1),
                                 threadsPerThreadgroup:.init(width:n,height:m,depth:1))
        enc.endEncoding()
        if target.mipmapLevelCount>1, let blit=list.makeBlitCommandEncoder(){
            blit.generateMipmaps(for:target)
            blit.endEncoding()
        }
        return true
    }
}
