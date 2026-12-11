// Mã QR: tạo QR từ clipboard, QR mở web dev server trên iPhone (cùng Wi-Fi), quét QR trên màn hình (⌃⌥Q).

import AppKit
import SwiftUI
import CoreImage.CIFilterBuiltins
import Vision

enum QR {
    static func image(for text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: out.extent.width, height: out.extent.height))
    }

    static func detect(in cg: CGImage) -> [String] {
        let req = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).compactMap(\.payloadStringValue)
    }

    /// IP của máy trong mạng LAN (Wi-Fi / Ethernet)
    static func lanIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var found: [String: String] = [:]
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = p.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            if !ip.hasPrefix("169.254") { found[name] = ip }
        }
        return found["en0"] ?? found.values.sorted().first
    }
}

struct QRView: View {
    let title: String
    let text: String
    var warning: String? = nil
    let onClose: () -> Void
    var onCenter: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                CircleButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Đưa ra giữa màn hình") { onCenter() }
                CircleButton(symbol: "xmark", help: "Đóng (esc)") { onClose() }
            }
            if let img = QR.image(for: text) {
                Image(nsImage: img).interpolation(.none).resizable()
                    .frame(width: 220, height: 220)
                    .padding(8).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Text("Nội dung quá dài để tạo QR").foregroundStyle(.secondary).frame(height: 236)
            }
            Text(text).font(.system(size: 11, design: .monospaced)).lineLimit(2).truncationMode(.middle)
            if let w = warning {
                Text(w).font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }
}

struct ScanResultView: View {
    let results: [String]
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "qrcode.viewfinder")
                Text(results.isEmpty ? "Không tìm thấy mã QR" : "Nội dung mã QR")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                CircleButton(symbol: "xmark", help: "Đóng (esc)") { onClose() }
            }
            if results.isEmpty {
                Text("Thử kéo chọn sát vùng có mã QR hơn.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(r).font(.system(size: 13)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            HStack {
                                Button("Chép") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(r, forType: .string)
                                    onClose()
                                }
                                if let u = URL(string: r), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
                                    Button("Mở link") { NSWorkspace.shared.open(u); onClose() }
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(12)
    }
}

final class QRController: NSObject, NSMenuDelegate {
    private let card = FloatingCard()
    weak var ocr: OCRController?

    func showQR(title: String, text: String, warning: String? = nil) {
        let h: CGFloat = warning == nil ? 330 : 380
        card.show(QRView(title: title, text: text, warning: warning,
                         onClose: { [weak self] in self?.card.close(restoreFocus: true) },
                         onCenter: { [weak self] in self?.card.center() }),
                  size: NSSize(width: 290, height: h), dragAnywhere: true)
    }

    @objc func fromClipboard() {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else { HUD.shared.show("Clipboard chưa có chữ để tạo QR", for: 1.5); return }
        showQR(title: "QR từ clipboard", text: s)
    }

    /// ⌃⌥Q: kéo chọn vùng màn hình có mã QR
    @objc func scan() {
        ocr?.captureRegion { [weak self] cg in
            let r = QR.detect(in: cg)
            DispatchQueue.main.async {
                guard let self else { return }
                self.card.show(ScanResultView(results: r) { [weak self] in self?.card.close(restoreFocus: true) },
                               size: NSSize(width: 380, height: r.isEmpty ? 110 : 200))
            }
        }
    }

    // Menu con "Mở web trên iPhone": liệt kê các server đang mở cổng, bấm vào hiện QR
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let ip = QR.lanIP() else {
            let it = NSMenuItem(title: "Máy chưa kết nối Wi-Fi / mạng LAN", action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
            return
        }
        let hidden: Set<String> = ["ControlCenter", "rapportd", "sharingd"]
        let servers = SysStats.runLsof()
            .filter { !hidden.contains($0.value.name) }
            .flatMap { pid, v in v.ports.map { (name: v.name, port: $0) } }
            .sorted { $0.port.port < $1.port.port }
        if servers.isEmpty {
            let it = NSMenuItem(title: "Không có server nào đang chạy", action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
        }
        for s in servers {
            let it = NSMenuItem(title: "\(s.port.isPublic ? "🟢" : "🟠") \(s.name)  :\(s.port.port)",
                                action: #selector(pickServer(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = ["url": "http://\(ip):\(s.port.port)", "public": s.port.isPublic,
                                    "name": s.name] as [String: Any]
            menu.addItem(it)
        }
        menu.addItem(.separator())
        let note = NSMenuItem(title: "🟢 iPhone vào được · 🟠 server chỉ nghe trên máy này", action: nil, keyEquivalent: "")
        note.isEnabled = false
        menu.addItem(note)
    }

    @objc private func pickServer(_ item: NSMenuItem) {
        guard let d = item.representedObject as? [String: Any], let url = d["url"] as? String else { return }
        let pub = d["public"] as? Bool ?? false
        let warning = pub
            ? "iPhone cần dùng chung Wi-Fi với máy Mac."
            : "⚠️ Server này chỉ nghe trên 127.0.0.1 nên iPhone chưa vào được. Chạy lại cho nghe mọi địa chỉ, ví dụ: Vite `npm run dev -- --host` · Next `next dev -H 0.0.0.0` · Python `python -m http.server --bind 0.0.0.0`"
        showQR(title: "Quét bằng iPhone để mở \(d["name"] as? String ?? "web")", text: url, warning: warning)
    }
}
