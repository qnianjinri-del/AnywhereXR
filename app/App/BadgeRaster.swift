// SPDX-License-Identifier: MIT
// Original livery layers live in Art/Pit and are covered by the separate art licence.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum BadgeProblem: LocalizedError {
    case unsupported, tooLarge, empty, missingLayer
    var errorDescription: String? {
        switch self {
        case .unsupported: "请选择可读取的 PNG、JPEG 或 HEIC 静态图片。"
        case .tooLarge: "请选择 32 MB 以内、总像素不超过 4,800 万的图片。"
        case .empty: "图片完全透明，请选择有可见内容的图案。"
        case .missingLayer: "维修间的底图不完整，请恢复默认涂装或重新准备资源。"
        }
    }
}

struct BadgeRaster: Sendable {
    let imageData: Data
    let spots: [String: [[Double]]]
    static let maxBytes = 32_000_000

    static func decode(_ bytes: Data) throws -> CGImage {
        guard !bytes.isEmpty,
              let src = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {throw BadgeProblem.unsupported}
        return image
    }

    // Convert only the selected image. Bake orientation into pixels, discard EXIF,
    // auxiliary images, GPS, file name and source URL. Never retain a file bookmark.
    static func readSelection(_ url: URL) throws -> Data {
        guard url.isFileURL else {throw BadgeProblem.unsupported}
        let scoped = url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        let props = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard props.isRegularFile == true, let n = props.fileSize, n > 0 else {throw BadgeProblem.unsupported}
        guard n <= maxBytes else {throw BadgeProblem.tooLarge}
        let stream = try FileHandle(forReadingFrom: url)
        defer {try? stream.close()}
        guard let data = try stream.read(upToCount: maxBytes + 1), data.count <= maxBytes else {throw BadgeProblem.tooLarge}
        return try normalize(data)
    }

    static func normalize(_ bytes: Data) throws -> Data {
        guard bytes.count <= maxBytes else {throw BadgeProblem.tooLarge}
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(bytes as CFData, opts),
              let identifier = CGImageSourceGetType(src) as String?,
              [UTType.png.identifier, UTType.jpeg.identifier, UTType.heic.identifier, UTType.heif.identifier].contains(identifier),
              CGImageSourceGetCount(src) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              min(w,h) > 0 else {throw BadgeProblem.unsupported}
        guard max(w,h) <= 32_768, w * h <= 48_000_000 else {throw BadgeProblem.tooLarge}
        let settings: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: 2048,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, settings as CFDictionary),
              let ctx = makeCanvas(thumb.width, thumb.height) else {throw BadgeProblem.unsupported}
        let rect = CGRect(x: 0, y: 0, width: thumb.width, height: thumb.height)
        ctx.clear(rect)
        ctx.draw(thumb, in: rect)
        guard let buffer = ctx.data?.assumingMemoryBound(to: UInt8.self) else {throw BadgeProblem.unsupported}
        var opaque = false
        for i in stride(from: 3, to: thumb.width * thumb.height * 4, by: 4) where buffer[i] > 5 {
            opaque = true
            break
        }
        guard opaque else {throw BadgeProblem.empty}
        let clean = NSMutableData()
        guard let pic = ctx.makeImage(),
              let writer = CGImageDestinationCreateWithData(clean, UTType.png.identifier as CFString, 1, nil)
              else {throw BadgeProblem.unsupported}
        CGImageDestinationAddImage(writer, pic, nil)
        guard CGImageDestinationFinalize(writer) else {throw BadgeProblem.unsupported}
        return clean as Data
    }

    static func makeCanvas(_ w: Int, _ h: Int) -> CGContext? {
        guard w > 0, h > 0, max(w,h) <= 8192, w*h <= 33_554_432,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {return nil}
        return CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
                         space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    }

    init(pixels: Data, folder: URL) throws {
        let file = folder.appendingPathComponent("BadgeLayout.json")
        let table = try JSONDecoder().decode([String:[[Double]]].self, from: Data(contentsOf: file))
        guard table.count > 0, table.count <= 64 else {throw BadgeProblem.missingLayer}
        for (name, cells) in table {
            guard !name.isEmpty, name.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber)}),
                  (1...12).contains(cells.count) else {throw BadgeProblem.missingLayer}
            for cell in cells {
                guard cell.count == 4, cell.allSatisfy({$0.isFinite && (0...1).contains($0)}),
                      min(cell[2],cell[3]) > 0, cell[0]+cell[2] <= 1.00001, cell[1]+cell[3] <= 1.00001
                      else {throw BadgeProblem.missingLayer}
            }
        }
        self.spots = table
        self.imageData = pixels
    }

    func overlay(_ key: String, folder: URL, longest: Int = 8192) throws -> CGImage {
        guard let placement = spots[key] else {throw BadgeProblem.missingLayer}
        let bg = folder.appendingPathComponent("Plain").appendingPathComponent(key)
            .appendingPathExtension(key == "BakePrint" ? "jpg" : "png")
        guard let src = CGImageSourceCreateWithURL(bg as CFURL, nil),
              let pw = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let bw = pw[kCGImagePropertyPixelWidth] as? Int, let bh = pw[kCGImagePropertyPixelHeight] as? Int,
              max(bw,bh) <= 8192, min(bw,bh) > 0, longest > 0 else {throw BadgeProblem.missingLayer}
        let base: CGImage?
        if max(bw,bh) > longest {
            let options: [CFString:Any] = [kCGImageSourceThumbnailMaxPixelSize: longest,
                                         kCGImageSourceCreateThumbnailFromImageAlways: true]
            base = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
        } else {
            base = CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        guard let base, let ctx = Self.makeCanvas(base.width,base.height) else {throw BadgeProblem.missingLayer}
        let badge = try Self.decode(imageData)
        let width = CGFloat(base.width), height = CGFloat(base.height)
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.setAlpha(key == "BakePrint" ? 0.88 : 1.0)
        // Panel rectangles were authored top-down. Keep lettering readable on both sides.
        for c in placement {
            let x = CGFloat(c[0]), y = CGFloat(c[1]), w = CGFloat(c[2]), h = CGFloat(c[3])
            let m = min(w*width/CGFloat(badge.width), h*height/CGFloat(badge.height))
            let size = CGSize(width: CGFloat(badge.width)*m, height: CGFloat(badge.height)*m)
            let origin = CGPoint(x: (x+w/2)*width-size.width/2, y: (1-y-h/2)*height-size.height/2)
            ctx.draw(badge, in: CGRect(origin:origin,size:size))
        }
        guard let final = ctx.makeImage() else {throw BadgeProblem.missingLayer}
        return final
    }

    /// The driving mirror uses a second, 8 × 8 atlas. Reuse the three full
    /// livery layers before mapping them into square tiles, preserving their UVs.
    func rearAtlas(folder: URL) throws -> CGImage {
        let src = try Self.decode(Data(contentsOf:folder.appendingPathComponent("Rear.png")))
        let extent = 2048, edge = 256
        guard src.width == extent, src.height == extent,
              let ctx = Self.makeCanvas(extent,extent) else {throw BadgeProblem.missingLayer}
        ctx.draw(src, in:CGRect(x:0,y:0,width:extent,height:extent))
        ctx.interpolationQuality = .high
        ctx.setBlendMode(.copy)
        for (slot, key) in [(12,"ParkSigns"),(30,"ShroudL"),(31,"ShroudR")] {
            let image = try overlay(key,folder:folder,longest:2048)
            // The UVs leave a one-pixel clamped gutter. The outer colour
            // is unchanged by the decal, so retain that gutter from the atlas.
            let x = (slot % 8)*edge+1, y = (7-slot/8)*edge+1
            ctx.draw(image, in:CGRect(x:x,y:y,width:edge-2,height:edge-2))
        }
        guard let result = ctx.makeImage() else {throw BadgeProblem.missingLayer}
        return result
    }
}
