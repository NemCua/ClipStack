// Chia sẻ file qua link công khai tạm thời (tmpfiles.org): tải lên → chép link → hiện mã QR.
// Dùng từ bảng ⌘⇧V (dòng ảnh) và menu chuột phải trong Finder (clipstack://share?time=24h&p=...).

import AppKit
import SwiftUI

enum LinkShare {
    /// (mã, tên hiển thị, số giây tự xóa) — tmpfiles.org cho 60 giây … 48 giờ
    static let times: [(code: String, name: String, seconds: Int)] = [
        ("1h", "1 giờ", 3600), ("6h", "6 giờ", 21600), ("24h", "24 giờ", 86400), ("48h", "2 ngày", 172800)]
    static var defaultTime: String {
        get {
            let v = UserDefaults.standard.string(forKey: "shareTime") ?? "24h"
            return times.contains { $0.code == v } ? v : "24h"
        }
        set { UserDefaults.standard.set(newValue, forKey: "shareTime") }
    }
    static func timeName(_ code: String) -> String { times.first { $0.code == code }?.name ?? code }

    /// Hiện mã QR (gắn từ AppDelegate)
    static var showQR: ((_ title: String, _ text: String) -> Void)?

    private static let endpoint = URL(string: "https://tmpfiles.org/api/v1/upload")!
    private static let maxBytes: Int64 = 100_000_000

    /// clipstack://share?time=24h&p=/a.png&p=/b.jpg
    static func handle(_ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let time = q.first { $0.name == "time" }?.value ?? defaultTime
        let files = q.filter { $0.name == "p" }.compactMap(\.value).map { URL(fileURLWithPath: $0) }
        share(files, time: time)
    }

    static func share(_ files: [URL], time: String) {
        let files = files.filter { url in
            var dir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &dir) && !dir.boolValue
        }
        guard !files.isEmpty else { HUD.shared.show("Chỉ chia sẻ được file, không chia sẻ thư mục", for: 2); return }
        let t = times.first { $0.code == time } ?? times[2]
        defaultTime = t.code
        let ui = UploadCard.shared
        ui.begin(files: files)
        Task {
            var links: [String] = []
            var errors: [String] = []
            for (i, f) in files.enumerated() {
                await MainActor.run { ui.model.current(index: i, file: f) }
                do {
                    links.append(try await upload(f, seconds: t.seconds) { p in
                        DispatchQueue.main.async { ui.model.progress = p }
                    })
                } catch {
                    errors.append(error.localizedDescription)
                    appLog("chia sẻ lỗi \(f.lastPathComponent): \(error.localizedDescription)")
                }
            }
            await MainActor.run { finish(links: links, errors: errors, time: t.name) }
        }
    }

    @MainActor private static func finish(links: [String], errors: [String], time: String) {
        guard !links.isEmpty else {
            NSSound(named: "Basso")?.play()
            UploadCard.shared.fail(errors.first ?? "Lỗi không rõ")
            return
        }
        UploadCard.shared.close()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(links.joined(separator: "\n"), forType: .string)
        NSSound(named: "Glass")?.play()
        if links.count == 1 {
            showQR?("Link tự xóa sau \(time) · đã chép link", links[0])
        } else {
            HUD.shared.show("🔗 Đã chép \(links.count) link (tự xóa sau \(time))"
                            + (errors.isEmpty ? "" : " · \(errors.count) file lỗi"), for: 3)
        }
    }

    private struct UploadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Báo theo tiến độ gửi dữ liệu
    private final class Progress: NSObject, URLSessionTaskDelegate {
        let onProgress: (Double) -> Void
        init(_ f: @escaping (Double) -> Void) { onProgress = f }
        func urlSession(_ s: URLSession, task: URLSessionTask, didSendBodyData _: Int64,
                        totalBytesSent sent: Int64, totalBytesExpectedToSend total: Int64) {
            if total > 0 { onProgress(Double(sent) / Double(total)) }
        }
    }

    private static func upload(_ file: URL, seconds: Int, progress: @escaping (Double) -> Void) async throws -> String {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        guard size <= maxBytes else { throw UploadError(message: "File lớn hơn 100 MB (giới hạn của tmpfiles.org)") }

        // Ghi thân yêu cầu ra file tạm rồi gửi từ file, để file lớn không phải nằm hết trong RAM
        let boundary = "ClipStack-\(UUID().uuidString)"
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let out = try FileHandle(forWritingTo: tmp)
        out.write(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"expire\"\r\n\r\n\(seconds)\r\n".utf8))
        let name = file.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        out.write(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        let input = try FileHandle(forReadingFrom: file)
        while let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty { out.write(chunk) }
        try input.close()
        out.write(Data("\r\n--\(boundary)--\r\n".utf8))
        try out.close()

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("ClipStack/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 300
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.upload(for: req, fromFile: tmp, delegate: Progress(progress))
        } catch {
            throw UploadError(message: "Không kết nối được tới tmpfiles.org (kiểm tra mạng)")
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let d = obj["data"] as? [String: Any], let url = d["url"] as? String, url.hasPrefix("http") {
            return url.replacingOccurrences(of: "http://", with: "https://")
        }
        // Không hiện nguyên trang HTML lỗi: chỉ báo ngắn theo mã lỗi
        switch code {
        case 413: throw UploadError(message: "File quá lớn để tải lên")
        case 429: throw UploadError(message: "Tải lên nhiều quá, đợi một lúc rồi thử lại")
        case 500...599: throw UploadError(message: "Máy chủ tmpfiles.org đang lỗi (mã \(code)), thử lại sau")
        default: throw UploadError(message: "Tải lên không được (mã \(code))")
        }
    }
}

// MARK: - Ô hiện tiến độ tải lên

final class UploadModel: ObservableObject {
    @Published var name = ""
    @Published var icon: NSImage?
    @Published var progress = 0.0
    @Published var index = 0
    @Published var count = 1
    @Published var error: String?

    func current(index: Int, file: URL) {
        self.index = index
        name = file.lastPathComponent
        icon = NSWorkspace.shared.icon(forFile: file.path)
        progress = 0
    }
}

struct UploadView: View {
    @ObservedObject var m: UploadModel
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                if let i = m.icon { Image(nsImage: i).resizable().frame(width: 36, height: 36) }
                Image(systemName: m.error == nil ? "arrow.up.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 15)).symbolRenderingMode(.palette)
                    .foregroundStyle(.white, m.error == nil ? Color.accentColor : Color.red)
                    .offset(x: 4, y: 4)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(m.error == nil ? (m.count > 1 ? "Đang tải lên \(m.index + 1)/\(m.count)" : "Đang tải lên")
                                        : "Không tải lên được")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if m.error == nil {
                        Text("\(Int(m.progress * 100))%").font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    } else {
                        Button(action: onClose) {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                .frame(width: 16, height: 16).background(Circle().fill(Color.primary.opacity(0.1)))
                        }.buttonStyle(.plain)
                    }
                }
                if let e = m.error {
                    Text(e).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                } else {
                    Text(m.name).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.12))
                            Capsule().fill(Color.accentColor)
                                .frame(width: max(6, g.size.width * CGFloat(m.progress)))
                                .animation(.easeOut(duration: 0.2), value: m.progress)
                        }
                    }
                    .frame(height: 5)
                }
            }
        }
        .padding(12)
        .frame(width: 300)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
    }
}

final class UploadCard {
    static let shared = UploadCard()
    let model = UploadModel()
    private var panel: NSPanel?
    private var closeWork: DispatchWorkItem?

    func begin(files: [URL]) {
        closeWork?.cancel()
        model.error = nil
        model.count = files.count
        if let f = files.first { model.current(index: 0, file: f) }
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 70),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: UploadView(m: model) { [weak self] in self?.close() })
            panel = p
        }
        guard let panel else { return }
        // góc trên bên phải màn hình đang có chuột, như thông báo của macOS
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let size = panel.contentView?.fittingSize ?? NSSize(width: 300, height: 70)
            panel.setFrame(NSRect(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 12,
                                  width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
    }

    func fail(_ message: String) {
        model.error = message
        let w = DispatchWorkItem { [weak self] in self?.close() }
        closeWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
    }

    func close() {
        closeWork?.cancel()
        panel?.orderOut(nil)
    }
}
