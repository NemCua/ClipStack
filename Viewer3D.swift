// Khung xem 3D dùng chung cho Quick Look (phím cách) và cửa sổ mở file của ClipStack.

import AppKit
import SceneKit

enum Viewer3D {
    /// Tải file 3D thành cảnh đã có đèn và camera. Trả về cảnh + dòng thông tin
    static func load(_ url: URL) throws -> (SCNScene, SCNNode, String) {
        let ext = url.pathExtension.lowercased()
        let scene: SCNScene
        var info: String
        if ext == "glb" || ext == "gltf" {
            let l = try GLTFLoader(url: url)
            scene = try l.makeScene()
            let st = l.stats
            info = (st.points > 0 && st.triangles == 0 ? "\(fmt(st.points)) điểm" : "\(fmt(st.triangles)) tam giác")
                + " · \(fmt(l.stats.vertices)) đỉnh · \(l.stats.meshes) mesh · \(l.stats.textures) ảnh"
        } else if ext == "fbx" {
            let l = try FBXLoader(url: url)
            scene = try l.makeScene()
            let st = l.stats
            info = "FBX \(st.version) · \(fmt(st.triangles)) tam giác · \(fmt(st.vertices)) đỉnh · \(st.meshes) mesh · \(st.textures) ảnh"
        } else {
            scene = try SCNScene(url: url, options: [.checkConsistency: false])
            info = ""
        }
        let cam = setup(scene)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }
            .map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
        info = [info, size].filter { !$0.isEmpty }.joined(separator: " · ")
        return (scene, cam, info)
    }

    private static func fmt(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.groupingSeparator = "."
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// Thêm ánh sáng môi trường + camera nhìn bao trọn mô hình
    static func setup(_ scene: SCNScene) -> SCNNode {
        scene.lightingEnvironment.contents = environmentImage()
        scene.lightingEnvironment.intensity = 1.1

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 650
        key.eulerAngles = SCNVector3(-0.8, 0.6, 0)
        scene.rootNode.addChildNode(key)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 150
        scene.rootNode.addChildNode(fill)

        var (mn, mx) = scene.rootNode.boundingBox
        if mn.x > mx.x { mn = SCNVector3(-1, -1, -1); mx = SCNVector3(1, 1, 1) }
        let center = SCNVector3((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, (mn.z + mx.z) / 2)
        let dx = mx.x - mn.x, dy = mx.y - mn.y, dz = mx.z - mn.z
        let radius = max(sqrt(dx * dx + dy * dy + dz * dz) / 2, 0.0001)

        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 40
        cam.camera?.zNear = Double(radius) * 0.01
        cam.camera?.zFar = Double(radius) * 100
        cam.camera?.wantsHDR = false
        let dist = radius / CGFloat(sin(20 * Double.pi / 180)) * 1.05
        let dir = SCNVector3(0.55, 0.35, 1.0)
        let dl = sqrt(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z)
        cam.position = SCNVector3(center.x + dir.x / dl * dist, center.y + dir.y / dl * dist, center.z + dir.z / dl * dist)
        cam.look(at: center)
        cam.name = "clipstack-cam"
        scene.rootNode.addChildNode(cam)
        let mark = SCNNode()
        mark.name = "clipstack-center"
        mark.position = center
        scene.rootNode.addChildNode(mark)
        return cam
    }

    /// Ảnh môi trường đơn giản (trời sáng phía trên, đất tối phía dưới) cho vật liệu PBR có phản chiếu
    private static func environmentImage() -> NSImage {
        let w = 256, h = 128
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        let g = NSGradient(colorsAndLocations:
            (NSColor(white: 0.25, alpha: 1), 0.0),
            (NSColor(white: 0.45, alpha: 1), 0.45),
            (NSColor(white: 0.95, alpha: 1), 0.55),
            (NSColor(white: 1.0, alpha: 1), 1.0))
        g?.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 90)
        img.unlockFocus()
        return img
    }

    /// View hoàn chỉnh: cảnh 3D xoay được + dòng thông tin + nút đặt lại góc nhìn
    static func makeView(for url: URL) -> NSView {
        do {
            let (scene, cam, info) = try load(url)
            return ModelView(scene: scene, camera: cam, info: info)
        } catch {
            NSLog("ClipStack 3D lỗi: %@", error.localizedDescription)
            return messageView("Không xem được file này", detail: error.localizedDescription)
        }
    }

    static func messageView(_ title: String, detail: String) -> NSView {
        let v = NSView()
        let t = NSTextField(wrappingLabelWithString: title + "\n\n" + detail)
        t.alignment = .center
        t.textColor = .secondaryLabelColor
        t.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(t)
        NSLayoutConstraint.activate([
            t.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            t.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            t.widthAnchor.constraint(lessThanOrEqualTo: v.widthAnchor, constant: -40),
        ])
        return v
    }

    /// Chụp ảnh tĩnh của cảnh (dùng để thử nghiệm / làm thumbnail)
    static func snapshot(_ url: URL, size: CGSize, dark: Bool = false, transparent: Bool = false) throws -> NSImage {
        let (scene, cam, _) = try load(url)
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene
        r.pointOfView = cam
        r.autoenablesDefaultLighting = false
        if dark { scene.background.contents = NSColor(calibratedWhite: 0.16, alpha: 1) }
        if transparent { scene.background.contents = NSColor.clear }
        return r.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
    }
}

final class ModelView: NSView {
    let scnView = SCNView()
    private let home: SCNMatrix4

    init(scene: SCNScene, camera: SCNNode, info: String) {
        home = camera.transform
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        scnView.scene = scene
        scnView.pointOfView = camera
        scnView.allowsCameraControl = true
        scnView.defaultCameraController.interactionMode = .orbitTurntable
        scnView.defaultCameraController.inertiaEnabled = true
        if let c = scene.rootNode.childNode(withName: "clipstack-center", recursively: false) {
            scnView.defaultCameraController.target = c.position
        }
        scnView.antialiasingMode = .multisampling4X
        scnView.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 1)
        scnView.autoresizingMask = [.width, .height]
        scnView.frame = bounds
        addSubview(scnView)

        let label = NSTextField(labelWithString: info + "   ·   kéo: xoay · cuộn: phóng · ⌥ kéo: dời · nhấn đúp: về góc đầu")
        label.font = .systemFont(ofSize: 11)
        label.textColor = NSColor(white: 1, alpha: 0.7)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
        ])
        let dbl = NSClickGestureRecognizer(target: self, action: #selector(resetCamera))
        dbl.numberOfClicksRequired = 2
        scnView.addGestureRecognizer(dbl)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc func resetCamera() {
        guard let pov = scnView.pointOfView else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.3
        pov.transform = home
        SCNTransaction.commit()
    }
}
