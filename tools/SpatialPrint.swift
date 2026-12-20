import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

// Convert separately rendered, rectified parallel camera negatives. Never derive
// a second eye from the first. Principal points stay on the original image centers.
struct Frame {
    let file:URL
    var image:CGImage {
        guard let src=CGImageSourceCreateWithURL(file as CFURL,nil),
              let pixels=CGImageSourceCreateImageAtIndex(src,0,nil) else{fatalError("Unreadable plate")}
        return pixels
    }
}

struct ParallelRig {
    let width:Int
    let height:Int
    let lens:Double     // 36 mm horizontal sensor
    let baseline:Double // actual render translation in m
    let correction:Int  // fraction x 10000
    var focal:Double {Double(width)*lens/36.0}
    var hfov:Double {2*atan(18.0/lens)*180.0/Double.pi}
    var matrix:[Double] {
        [focal,0,Double(width)*0.5, 0,focal,Double(height)*0.5, 0,0,1]
    }
    func tags(_ side:Int)->CFDictionary {
        let pinhole:[CFString:Any]=[
            kIIOCameraModel_ModelType:kIIOCameraModelType_SimplifiedPinhole,
            kIIOCameraModel_Intrinsics:matrix]
        let origin:[Double]=[Double(side)*baseline,0,0]
        let upright:[Double]=[1,0,0,0,1,0,0,0,1]
        let pose:[CFString:Any]=[
            kIIOCameraExtrinsics_Rotation:upright,
            kIIOCameraExtrinsics_Position:origin]
        let eye=side==0 ? kCGImagePropertyGroupImageIsLeftImage:kCGImagePropertyGroupImageIsRightImage
        let pair:[CFString:Any]=[kCGImagePropertyGroupImageDisparityAdjustment:correction,
            eye:true,kCGImagePropertyGroupIndex:0,kCGImagePropertyGroupType:kCGImagePropertyGroupTypeStereoPair]
        let optics:[CFString:Any]=[kIIOMetadata_CameraModelKey:pinhole,kIIOMetadata_CameraExtrinsicsKey:pose]
        let properties:[CFString:Any]=[kCGImageDestinationLossyCompressionQuality:0.974,
            kCGImagePropertyGroups:pair,kCGImagePropertyHEIFDictionary:optics,kCGImagePropertyHasAlpha:false]
        return properties as CFDictionary
    }
    func verify(_ file:URL) throws {
        guard let readback=CGImageSourceCreateWithURL(file as CFURL,nil),CGImageSourceGetCount(readback)==2 else{throw StereoError.pair}
        guard let header=CGImageSourceCopyProperties(readback,nil) as? [CFString:Any] else{throw StereoError.metadata}
        if CommandLine.arguments.contains("--report") {print(header)}
        guard let groups=header[kCGImagePropertyGroups] as? [[CFString:Any]],groups.count==1 else{throw StereoError.metadata}
        let g=groups[0]
        guard (g[kCGImagePropertyGroupType] as? String)==(kCGImagePropertyGroupTypeStereoPair as String),
              (g[kCGImagePropertyGroupImageIndexLeft] as? NSNumber)?.intValue==0,
              (g[kCGImagePropertyGroupImageIndexRight] as? NSNumber)?.intValue==1,
              (g[kCGImagePropertyGroupImageDisparityAdjustment] as? NSNumber)?.intValue==correction else{throw StereoError.metadata}
        for slot in [0,1] {
            try autoreleasepool {
                guard let properties=CGImageSourceCopyPropertiesAtIndex(readback,slot,nil) as? [CFString:Any],
                      let pixels=CGImageSourceCreateImageAtIndex(readback,slot,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
                      pixels.width==width,pixels.height==height else{throw StereoError.size}
                if CommandLine.arguments.contains("--report") {print(properties)}
                guard let md=properties[kCGImagePropertyHEIFDictionary] as? [CFString:Any],
                      let pose=md[kIIOMetadata_CameraExtrinsicsKey] as? [CFString:Any],
                      let camera=md[kIIOMetadata_CameraModelKey] as? [CFString:Any],
                      let position=pose[kIIOCameraExtrinsics_Position] as? [Double],position.count==3,
                      let rotation=pose[kIIOCameraExtrinsics_Rotation] as? [Double],rotation.count==9,
                      let intrinsics=camera[kIIOCameraModel_Intrinsics] as? [Double],intrinsics.count==9 else{throw StereoError.calibration}
                let measured=[position[0]-Double(slot)*baseline,position[1],position[2]]
                guard measured.map({abs($0)}).max()!<0.000002,
                      zip(rotation,[1.0,0,0,0,1,0,0,0,1]).allSatisfy({abs($0-$1)<0.00002}),
                      zip(intrinsics,matrix).allSatisfy({abs($0-$1)<0.05}) else{throw StereoError.alignment}
            }
        }
    }
}
enum StereoError:Error {case pair,size,metadata,calibration,alignment,encode}
@main struct Stereo {
    static func compose() throws {
        let args=CommandLine.arguments
        guard args.count>=7 else{throw StereoError.pair}
        let eyes=args[1...2].map{Frame(file:URL(fileURLWithPath:$0))}
        let out=URL(fileURLWithPath:args[3])
        let first=eyes[0].image
        let rig=ParallelRig(width:first.width,height:first.height,lens:Double(args[4])!,
                            baseline:Double(args[5])!/1000,correction:Int(args[6])!)
        guard eyes[0].file != eyes[1].file,rig.hfov<130,rig.baseline>0,
              rig.baseline<0.5,abs(rig.correction)<=350 else{throw StereoError.pair}
        if !args.contains("--read") {
            guard let file=CGImageDestinationCreateWithURL(out as CFURL,UTType.heic.identifier as CFString,2,nil) else{throw StereoError.encode}
            CGImageDestinationAddImage(file,first,rig.tags(0))
            let second=eyes[1].image
            guard second.width==first.width,second.height==first.height else{throw StereoError.size}
            CGImageDestinationAddImage(file,second,rig.tags(1))
            guard CGImageDestinationFinalize(file) else{throw StereoError.encode}
        }
        try rig.verify(out)
        print("Verified",first.width,first.height,"px/eye","HFOV",rig.hfov,"baseline",rig.baseline,"HDA",rig.correction)
    }
    static func main() {
        do {try compose()}catch { print("ERROR",error);exit(5) }
    }
}
