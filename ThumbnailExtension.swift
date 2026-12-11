// Ảnh thu nhỏ trong Finder cho file 3D (.glb / .gltf / .fbx): vẽ mô hình lên icon thay cho icon chung.
// Finder tự lưu ảnh lại, mỗi file chỉ vẽ một lần (tới khi file đổi).

import AppKit
import QuickLookThumbnailing

@objc(ThumbnailProvider)
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest,
                                   _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        let size = request.maximumSize
        let px = CGSize(width: size.width * request.scale, height: size.height * request.scale)
        do {
            let img = try Viewer3D.snapshot(request.fileURL, size: px, transparent: true)
            handler(QLThumbnailReply(contextSize: size, currentContextDrawing: {
                img.draw(in: NSRect(origin: .zero, size: size))
                return true
            }), nil)
        } catch {
            handler(nil, error)
        }
    }
}
