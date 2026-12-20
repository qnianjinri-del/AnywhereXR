// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

@main
struct TestBadge {
    static func assertOK(_ condition: Bool, _ reason: String) {
        if !condition {FileHandle.standardError.write(Data(("FAIL "+reason+"\n").utf8));exit(2)}
    }
    static func png(_ image: CGImage, _ prop: [CFString: Any] = [:]) -> Data {
        let bytes = NSMutableData()
        let file = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, image, prop as CFDictionary)
        assertOK(CGImageDestinationFinalize(file), "fixture write")
        return bytes as Data
    }
    static func main() throws {
        guard CommandLine.arguments.count >= 2 else {print("Usage: test-badge app/Art/Pit [preview directory]"); exit(2)}
        let pit = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
        defer {try? FileManager.default.removeItem(at:fixture)}
        let canvas = BadgeRaster.makeCanvas(2048, 768)!
        let rect = CGRect(x:0,y:0,width:2048,height:768)
        canvas.clear(rect)
        let clear = png(canvas.makeImage()!)
        let blue = CGColor(srgbRed:0,green:0.96,blue:1,alpha:1)
        let red = CGColor(srgbRed:1,green:0.03,blue:0.62,alpha:1)
        canvas.setFillColor(red);canvas.fill(CGRect(x:0,y:0,width:2048,height:384))
        canvas.setFillColor(blue);canvas.fill(CGRect(x:0,y:384,width:2048,height:384))
        canvas.clear(CGRect(x:1750,y:120,width:205,height:558))
        let pixels = png(canvas.makeImage()!, [kCGImagePropertyTIFFDictionary:[kCGImagePropertyTIFFArtist:"private test identifier"]])
        try pixels.write(to:fixture)
        let structured = try BadgeRaster.readSelection(fixture)
        let first = try BadgeRaster.decode(structured)
        assertOK(first.width==2048 && first.height==768,"source resolution")
        let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(structured as CFData,nil)!,0,nil) as? [CFString:Any]
        assertOK(props?[kCGImagePropertyGPSDictionary]==nil && !String(describing:props).contains("private test identifier"),"source metadata leaked")
        let untouched = try Data(contentsOf:fixture)
        assertOK(untouched==pixels,"source changed")
        var fail = 0
        for bytes in [Data(),Data([1,2,3]),clear,Data(repeating:0,count:BadgeRaster.maxBytes+1)] {
            do {_ = try BadgeRaster.normalize(bytes)}
            catch {fail += 1}
        }
        assertOK(fail==4,"bad or transparent imports must fail")
        let layer = try BadgeRaster(pixels:structured,folder:pit)
        var hits=0
        for key in layer.spots.keys.sorted() {
            let count: Int = try autoreleasepool {
                let result = try layer.overlay(key,folder:pit)
                let w=result.width,h=result.height
                guard let map=BadgeRaster.makeCanvas(w,h) else {throw BadgeProblem.missingLayer}
                map.draw(result,in:CGRect(x:0,y:0,width:w,height:h))
                let p = map.data!.assumingMemoryBound(to: UInt8.self)
                for rect in layer.spots[key]! {
                    let x=Int((rect[0]+rect[2]/2)*Double(w))
                    let y=Int((rect[1]+rect[3]/2)*Double(h))
                    let delta = max(1,Int(min(rect[2]*Double(w)*0.375,rect[3]*Double(h))*0.25))
                    let a=((y-delta)*w+x)*4, b=((y+delta)*w+x)*4
                    assertOK(p[a]<60 && p[a+1]>185 && p[a+2]>180 && p[b]>190 && p[b+1]<80 && p[b+2]>90,"top/bottom reversed or slot missing in \(key)")
                }
                if CommandLine.arguments.count > 2 {
                    let thumb = try layer.overlay(key,folder:pit,longest:800)
                    try png(thumb).write(to:URL(fileURLWithPath:CommandLine.arguments[2]).appendingPathComponent(key+".png"))
                }
                return layer.spots[key]!.count
            }
            hits+=count
        }
        let mirror = try layer.rearAtlas(folder:pit)
        guard let canvas=BadgeRaster.makeCanvas(2048,2048) else {throw BadgeProblem.missingLayer}
        canvas.draw(mirror,in:CGRect(x:0,y:0,width:2048,height:2048))
        let pix = canvas.data!.assumingMemoryBound(to:UInt8.self)
        for (slot,name) in [(12,"ParkSigns"),(30,"ShroudL"),(31,"ShroudR")] {
            for rect in layer.spots[name]! {
                let x=(slot%8)*256+1+Int((rect[0]+rect[2]/2)*254)
                let y=(slot/8)*256+1+Int((rect[1]+rect[3]/2)*254)
                var count=0
                for yy in (y-3)...(y+3) {
                    for xx in (x-3)...(x+3) {
                        let p=(yy*2048+xx)*4
                        if (pix[p]<80 && pix[p+1]>140 && pix[p+2]>140) ||
                            (pix[p]>150 && pix[p+1]<100 && pix[p+2]>70) {count+=1}
                    }
                }
                assertOK(count>=3,"mirror tile \(slot) is missing its livery near \(x), \(y)")
            }
        }
        if CommandLine.arguments.count > 2 {
            try png(mirror).write(to:URL(fileURLWithPath:CommandLine.arguments[2]).appendingPathComponent("Mirror.png"))
        }
        print("PASS 3 dynamic mirror tiles")
        assertOK(hits==17,"expected 17 mapped rectangles")
        print("PASS",hits,"registered placements,",layer.spots.count,"texture layers. Fault handling and metadata removal verified.")
    }
}
