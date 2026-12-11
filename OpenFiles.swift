// Mở file 3D (.glb / .gltf / .fbx) bằng ClipStack: nhấn đúp trong Finder hoặc chuột phải → Mở bằng → ClipStack

import AppKit

final class ModelWindows: NSObject, NSWindowDelegate {
    static let shared = ModelWindows()
    private var windows: [NSWindow] = []

    func open(_ url: URL) {
        if let w = windows.first(where: { $0.representedURL == url }) {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = url.lastPathComponent
        w.representedURL = url
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = Viewer3D.makeView(for: url)
        w.contentMinSize = NSSize(width: 320, height: 240)
        if let last = windows.last { w.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 24, y: last.frame.maxY - 24)) }
        else { w.center() }
        windows.append(w)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        appLog("mở 3D: \(url.lastPathComponent)")
    }

    func windowWillClose(_ n: Notification) {
        guard let w = n.object as? NSWindow else { return }
        w.contentView = nil   // giải phóng cảnh 3D ngay
        windows.removeAll { $0 === w }
    }
}

// MARK: - Tạo file mới (yêu cầu từ menu chuột phải của Finder)

enum NewFileMaker {
    /// clipstack://terminal?dir=/đường/dẫn → cửa sổ Terminal mới, đã cd sẵn vào thư mục
    static func openTerminal(_ url: URL) {
        guard let dir = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "dir" })?.value
        else { return }
        let term = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([URL(fileURLWithPath: dir, isDirectory: true)], withApplicationAt: term,
                                configuration: NSWorkspace.OpenConfiguration())
        appLog("mở Terminal tại thư mục")
    }

    /// clipstack://new?ext=gd&dir=/đường/dẫn
    static func handle(_ url: URL) {
        guard url.host == "new",
              let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let ext = q.first(where: { $0.name == "ext" })?.value,
              let kind = NewFileKind.all.first(where: { $0.ext == ext }),
              let dirPath = q.first(where: { $0.name == "dir" })?.value else { return }
        let dir = URL(fileURLWithPath: dirPath, isDirectory: true)
        let fm = FileManager.default
        var file = dir.appendingPathComponent("Không tên.\(ext)")
        var n = 2
        while fm.fileExists(atPath: file.path) {
            file = dir.appendingPathComponent("Không tên \(n).\(ext)"); n += 1
        }
        do {
            try kind.content.write(to: file, atomically: false, encoding: .utf8)
            if ext == "sh" { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
        } catch {
            let a = NSAlert()
            a.messageText = "Không tạo được file"
            a.informativeText = error.localizedDescription
            NSApp.activate()
            a.runModal()
            return
        }
        appLog("tạo file mới: .\(ext)")
        // Chọn file mới trong Finder và bật đổi tên luôn (như Windows)
        let desktop = fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").standardizedFileURL.path
        if dir.standardizedFileURL.path != desktop {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder", AXIsProcessTrusted() else { return }
            let src = CGEventSource(stateID: .combinedSessionState)
            CGEvent(keyboardEventSource: src, virtualKey: 36, keyDown: true)?.post(tap: .cghidEventTap)
            CGEvent(keyboardEventSource: src, virtualKey: 36, keyDown: false)?.post(tap: .cghidEventTap)
        }
    }
}
