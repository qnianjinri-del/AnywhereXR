import Metal
import RealityKit
import Foundation
@main enum CheckPacking {
    @MainActor static func main() async throws {
        guard let gpu=MTLCreateSystemDefaultDevice() else {return}
        var result=[TextureResource]()
        for arg in CommandLine.arguments.dropFirst() {
            let url=URL(fileURLWithPath:arg)
            let resource=try await MipChain.load(url)
            print(url.lastPathComponent,resource.width,resource.height,gpu.currentAllocatedSize>>20)
            result.append(resource)
        }
        print("maps checked",result.count)
    }
}
