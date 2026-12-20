// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum BadgeVault {
    static func directory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        var directory = base.appendingPathComponent("PrivateLivery", isDirectory:true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        return directory
    }
    static func current() -> Data? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {return nil}
        let file = base.appendingPathComponent("PrivateLivery/Decal.png")
        guard let count = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              count > 0, count <= BadgeRaster.maxBytes else {return nil}
        return try? Data(contentsOf:file, options:.mappedIfSafe)
    }
    static func save(_ pixels: Data?) throws {
        let target = try directory().appendingPathComponent("Decal.png")
        if let pixels {try pixels.write(to:target, options:[.atomic,.completeFileProtection])}
        else if FileManager.default.fileExists(atPath:target.path) {try FileManager.default.removeItem(at:target)}
    }
    static func layer(in folder: URL) -> BadgeRaster? {
        guard folder.lastPathComponent == "Pit", let data = current(),
              (try? BadgeRaster.decode(data)) != nil else {return nil}
        return try? BadgeRaster(pixels:data, folder:folder)
    }
}

struct BadgeWorkbench: View {
    @Environment(\.dismiss) private var dismiss
    let changed: () -> Void
    @State private var picker = false
    @State private var busy = false
    @State private var pixels: Data?
    @State private var initial: Data?
    @State private var preview: UIImage?
    @State private var note: String?

    @MainActor private func show(_ data: Data?) async throws {
        let folder = Art.file("Pit")
        let photo = try await Task.detached(priority:.userInitiated) { () throws -> CGImage in
            if let data {
                let raster = try BadgeRaster(pixels:data,folder:folder)
                return try raster.overlay("ShroudL",folder:folder,longest:1350)
            }
            return try BadgeRaster.decode(Data(contentsOf:folder.appendingPathComponent("ShroudL.png")))
        }.value
        preview = UIImage(cgImage:photo)
        pixels = data
        note = nil
    }

    @MainActor private func load(_ url: URL?) {
        guard !busy else {return}
        busy = true
        Task {
            defer {busy = false}
            do {
                var data: Data?
                if let url {
                    data = try await Task.detached(priority:.userInitiated) {try BadgeRaster.readSelection(url)}.value
                }
                try await show(data)
            } catch {note = (error as? BadgeProblem)?.errorDescription ?? "图片读取失败。请确认文件已下载到本机。"}
        }
    }

    @MainActor private func apply() {
        guard !busy, pixels != initial else {return}
        busy = true
        do {
            try BadgeVault.save(pixels)
            dismiss()
            changed()
        } catch {
            busy = false
            note = "保存失败，原涂装仍在。请检查可用空间。"
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text("一号车 · 本地图案").font(.title2.bold())
                    Text("先预览左侧引擎盖，再应用到整套涂装。").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button {dismiss()} label:{Image(systemName:"xmark")}.buttonBorderShape(.circle).accessibilityLabel("取消")
            }
            ZStack {
                Color(red:0.066,green:0.098,blue:0.20)
                if let preview {
                    Image(uiImage:preview).resizable().scaledToFit().accessibilityLabel("引擎盖涂装预览")
                }
                if busy {ProgressView().controlSize(.large)}
            }.frame(width:626,height:253).clipShape(.rect(cornerRadius:22))
            Text("仅选择你有权使用的图片。推荐横向透明 PNG，也支持 JPEG 和 HEIC。应用只在本机保存处理后的图案，不上传原图。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let note {Text(note).font(.callout).foregroundStyle(.orange)}
            HStack(spacing:14) {
                Button {picker = true} label:{Label("选择图片",systemImage:"photo.on.rectangle.angled")}
                Button("恢复默认"){load(nil)}.disabled(pixels == nil)
                Spacer()
                Button("应用涂装"){apply()}.buttonStyle(.borderedProminent).disabled(pixels == initial)
            }.disabled(busy)
        }
        .padding(31).frame(width:688).fixedSize(horizontal:false,vertical:true)
        .fileImporter(isPresented:$picker,allowedContentTypes:[.png,.jpeg,.heic,.heif]) { result in
            switch result {
            case .success(let url):load(url)
            case .failure(let error):if (error as NSError).code != NSUserCancelledError {note = "未能打开所选图片。"}
            }
        }
        .task {
            initial = BadgeVault.current()
            pixels = initial
            busy = true
            do {try await show(initial)}
            catch {note = "预览读取失败，可恢复默认涂装或重新选择图片。"}
            busy = false
        }
    }
}
