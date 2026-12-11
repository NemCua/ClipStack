// 1) Lấy màu trên màn hình (⌃⌥C): kính lúp của macOS, bấm vào đâu lấy mã màu ở đó → chép HEX.
// 2) Chuột phải file trong Finder → Chuyển sang PNG / JPEG / WebP / MP4 (dành cho ảnh HEIC, video MOV từ iPhone).
//    File mới nằm cạnh file gốc, file gốc giữ nguyên.

import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Lấy màu

enum ColorPick {
    private static var sampler: NSColorSampler?

    static func start() {
        guard sampler == nil else { return }
        let s = NSColorSampler()
        sampler = s
        s.show { color in
            sampler = nil
            guard let c = color?.usingColorSpace(.sRGB) else { return }   // bấm Esc thì color = nil
            let r = Int((c.redComponent * 255).rounded())
            let g = Int((c.greenComponent * 255).rounded())
            let b = Int((c.blueComponent * 255).rounded())
            let hex = String(format: "#%02X%02X%02X", r, g, b)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            HUD.shared.show("\(hex)   rgb(\(r), \(g), \(b))   · đã chép", color: c, for: 2.5)
        }
    }
}

// MARK: - Chuyển đổi file

enum Convert {
    enum ImageFormat: String { case png, jpeg, webp
        var ext: String { self == .jpeg ? "jpg" : rawValue }
        var label: String { rawValue.uppercased() }
    }

    static var cwebpPath: String? {
        ["/opt/homebrew/bin/cwebp", "/usr/local/bin/cwebp"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// "IMG_1234.HEIC" → "IMG_1234.jpg"; trùng tên thì "IMG_1234 2.jpg"
    static func outputURL(for src: URL, ext: String) -> URL {
        outputURL(dir: src.deletingLastPathComponent(), base: src.deletingPathExtension().lastPathComponent,
                  ext: ext, original: src)
    }

    static func outputURL(dir: URL, base: String, ext: String, original src: URL) -> URL {
        var url = dir.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) || url.path == src.path {
            url = dir.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    /// Ảnh đã xoay đúng chiều (ảnh iPhone hay lưu xoay bằng metadata) + metadata đã đặt hướng = 1
    static func uprightImage(_ src: URL) -> (CGImage, CFDictionary?)? {
        guard let s = CGImageSourceCreateWithURL(src as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return nil }
        let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h, 1),
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(s, 0, opts as CFDictionary) else { return nil }
        var meta = props
        meta[kCGImagePropertyOrientation] = 1
        if var tiff = meta[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            meta[kCGImagePropertyTIFFDictionary] = tiff
        }
        return (img, meta as CFDictionary)
    }

    static func image(_ src: URL, to fmt: ImageFormat) throws -> URL {
        guard let (img, meta) = uprightImage(src) else { throw msg("Không đọc được ảnh \(src.lastPathComponent)") }
        let out = outputURL(for: src, ext: fmt.ext)
        if fmt == .webp {
            guard let cwebp = cwebpPath else { throw msg("Cần cwebp để xuất WebP: brew install webp") }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: tmp) }
            try write(img, meta: nil, to: tmp, type: UTType.png.identifier, quality: nil)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: cwebp)
            p.arguments = ["-quiet", "-q", "85", "-metadata", "none", tmp.path, "-o", out.path]
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw msg("cwebp lỗi với \(src.lastPathComponent)") }
        } else {
            let type = fmt == .png ? UTType.png.identifier : UTType.jpeg.identifier
            try write(img, meta: meta, to: out, type: type, quality: fmt == .jpeg ? 0.9 : nil)
        }
        return out
    }

    private static func write(_ img: CGImage, meta: CFDictionary?, to url: URL, type: String, quality: Double?) throws {
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else {
            throw msg("Không tạo được file \(url.lastPathComponent)")
        }
        var props = (meta as? [CFString: Any]) ?? [:]
        if let q = quality { props[kCGImageDestinationLossyCompressionQuality] = q }
        CGImageDestinationAddImage(d, img, props as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw msg("Ghi file lỗi: \(url.lastPathComponent)") }
    }

    /// Phóng to ảnh: pixel = giữ nét từng điểm ảnh (pixel art), không thì làm mịn (Lanczos + làm nét nhẹ).
    /// Kết quả "<tên> @2x.png" cạnh ảnh gốc.
    static func upscale(_ src: URL, factor: Int, pixel: Bool) throws -> URL {
        guard let (img, _) = uprightImage(src) else { throw msg("Không đọc được ảnh \(src.lastPathComponent)") }
        let w = img.width * factor, h = img.height * factor
        guard w <= 20000, h <= 20000 else { throw msg("Ảnh quá lớn để phóng ×\(factor)") }
        let out: CGImage
        if pixel {
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw msg("Thiếu bộ nhớ") }
            ctx.interpolationQuality = .none
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let o = ctx.makeImage() else { throw msg("Phóng ảnh lỗi") }
            out = o
        } else {
            let ci = CIImage(cgImage: img)
            let f = CIFilter.lanczosScaleTransform()
            f.inputImage = ci.clampedToExtent()
            f.scale = Float(factor)
            f.aspectRatio = 1
            let sharp = CIFilter.sharpenLuminance()
            sharp.inputImage = f.outputImage
            sharp.sharpness = 0.3
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            guard let r = sharp.outputImage?.cropped(to: rect),
                  let o = CIContext().createCGImage(r, from: rect, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else {
                throw msg("Phóng ảnh lỗi")
            }
            out = o
        }
        let dst = outputURL(dir: src.deletingLastPathComponent(), base: src.deletingPathExtension().lastPathComponent + " @\(factor)x",
                            ext: "png", original: src)
        try write(out, meta: nil, to: dst, type: UTType.png.identifier, quality: nil)
        return dst
    }

    /// Tách nền: dùng bộ tách chủ thể của macOS (như "Sao chép chủ thể" trong app Ảnh),
    /// chạy trên Neural Engine / GPU của máy. Kết quả: PNG nền trong suốt, cùng kích thước ảnh gốc.
    static func removeBackground(_ src: URL) throws -> URL {
        guard let (img, _) = uprightImage(src) else { throw msg("Không đọc được ảnh \(src.lastPathComponent)") }
        let handler = VNImageRequestHandler(cgImage: img)
        let req = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([req])
        guard let obs = req.results?.first, !obs.allInstances.isEmpty else {
            throw msg("Không tìm thấy chủ thể trong \(src.lastPathComponent)")
        }
        let buf = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler,
                                              croppedToInstancesExtent: false)
        // "Meo.HEIC" → "Meo - tách nền.png" (trùng thì thêm số)
        let out = outputURL(dir: src.deletingLastPathComponent(),
                            base: src.deletingPathExtension().lastPathComponent + " - tách nền",
                            ext: "png", original: src)
        let ci = CIImage(cvPixelBuffer: buf)
        try CIContext().writePNGRepresentation(of: ci, to: out, format: .RGBA8,
                                               colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return out
    }

    /// MOV → MP4. Mặc định giữ nguyên chất lượng (nhanh, không nén lại).
    /// h264 = true: nén lại sang H.264 để máy/app cũ nào cũng mở được (chậm hơn).
    static func video(_ src: URL, h264: Bool, started: @escaping (AVAssetExportSession) -> Void = { _ in },
                      done: @escaping (Result<URL, Error>) -> Void) {
        let asset = AVURLAsset(url: src)
        let out = outputURL(for: src, ext: "mp4")
        func run(_ preset: String, fallback: String?) {
            guard let ex = AVAssetExportSession(asset: asset, presetName: preset) else {
                done(.failure(msg("Không chuyển được \(src.lastPathComponent)"))); return
            }
            ex.outputURL = out
            ex.outputFileType = .mp4
            ex.shouldOptimizeForNetworkUse = true
            started(ex)
            ex.exportAsynchronously {
                if ex.status == .completed { done(.success(out)); return }
                try? FileManager.default.removeItem(at: out)
                if ex.status == .cancelled { done(.failure(msg("Đã hủy"))); return }
                if let fb = fallback { run(fb, fallback: nil); return }   // giữ nguyên không được thì nén lại
                done(.failure(ex.error ?? msg("Chuyển video lỗi")))
            }
        }
        if h264 { run(AVAssetExportPresetHighestQuality, fallback: nil) }
        else { run(AVAssetExportPresetPassthrough, fallback: AVAssetExportPresetHighestQuality) }
    }

    static func msg(_ s: String) -> NSError { NSError(domain: "ClipStack", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }
}

// MARK: - Mục chuột phải trong Finder (macOS Services, khai báo trong Info.plist)

final class ServiceProvider: NSObject {
    private func files(_ pb: NSPasteboard) -> [URL] {
        (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    private func convertImages(_ pb: NSPasteboard, _ fmt: Convert.ImageFormat) {
        TaskProgress.batch("Đang chuyển sang \(fmt.label)", files: files(pb), symbol: "photo", log: "convert \(fmt.rawValue)",
                           doneTitle: { "Đã chuyển \($0) ảnh sang \(fmt.label)" }) { _ = try Convert.image($0, to: fmt) }
    }

    /// Video: % thật từ bộ chuyển của macOS, × hủy video đang chuyển (xóa file dở)
    private func convertVideos(_ pb: NSPasteboard, h264: Bool) {
        var queue = files(pb)
        guard !queue.isEmpty else { return }
        let total = queue.count
        var ok = 0
        var lastError: String?
        var current: AVAssetExportSession?
        var timer: Timer?
        let t = TaskProgress.start("Đang chuyển sang MP4", detail: queue[0].lastPathComponent, value: 0,
                                   file: total == 1 ? queue[0] : nil, symbol: "film", onCancel: { current?.cancelExport() })
        func next() {
            guard !queue.isEmpty, !t.isCancelled else {
                DispatchQueue.main.async {
                    timer?.invalidate()
                    if t.isCancelled { return }
                    if let e = lastError { t.update(nil, detail: e); t.fail("Xong \(ok)/\(total) video") }
                    else { t.update(1); t.finish("Đã chuyển \(ok) video sang MP4") }
                }
                return
            }
            let u = queue.removeFirst()
            let i = total - queue.count - 1
            t.update(Double(i) / Double(total), detail: total > 1 ? "\(i + 1)/\(total) · \(u.lastPathComponent)" : u.lastPathComponent)
            Convert.video(u, h264: h264, started: { ex in
                DispatchQueue.main.async {
                    current = ex
                    timer?.invalidate()
                    timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                        t.update((Double(i) + Double(ex.progress)) / Double(total))
                    }
                }
            }) { r in
                switch r {
                case .success: ok += 1
                case .failure(let e): lastError = e.localizedDescription
                }
                appLog("convert mp4 \(u.lastPathComponent): \(r)")
                next()
            }
        }
        next()
    }

    @objc func toPNG(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { convertImages(pb, .png) }
    @objc func toJPEG(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { convertImages(pb, .jpeg) }
    @objc func toWebP(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { convertImages(pb, .webp) }
    @objc func removeBG(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        TaskProgress.batch("Đang tách nền", files: files(pb), symbol: "person.crop.rectangle", log: "removeBG",
                           doneTitle: { "Đã tách nền \($0) ảnh" }) { _ = try Convert.removeBackground($0) }
    }
    private func upscale(_ pb: NSPasteboard, factor: Int, pixel: Bool) {
        TaskProgress.batch("Đang phóng to ×\(factor)", files: files(pb), symbol: "arrow.up.left.and.arrow.down.right",
                           log: "upscale x\(factor) pixel=\(pixel)",
                           doneTitle: { "Đã phóng to ×\(factor) \($0) ảnh" }) { _ = try Convert.upscale($0, factor: factor, pixel: pixel) }
    }
    @objc func up2(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { upscale(pb, factor: 2, pixel: false) }
    @objc func up4(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { upscale(pb, factor: 4, pixel: false) }
    @objc func px2(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { upscale(pb, factor: 2, pixel: true) }
    @objc func px4(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { upscale(pb, factor: 4, pixel: true) }
    @objc func px8(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { upscale(pb, factor: 8, pixel: true) }

    @objc func toMP4(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { convertVideos(pb, h264: false) }
    @objc func toMP4H264(_ pb: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) { convertVideos(pb, h264: true) }
}
