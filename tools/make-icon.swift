// Vẽ logo ClipStack: chồng thẻ (lịch sử clipboard) trên nền bo góc kiểu macOS.
// Chạy: swift tools/make-icon.swift assets/logo.png   (ảnh 1024×1024)
import AppKit

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// nền: ô bo góc theo lưới icon macOS (824×824, chừa lề cho bóng)
let bg = CGRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = CGPath(roundedRect: bg, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(bgPath); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bgPath); ctx.clip()
let cs = CGColorSpaceCreateDeviceRGB()
let grad = CGGradient(colorsSpace: cs, colors: [
    NSColor(srgbRed: 0.36, green: 0.30, blue: 0.98, alpha: 1).cgColor,   // tím
    NSColor(srgbRed: 0.13, green: 0.55, blue: 0.98, alpha: 1).cgColor,   // xanh dương
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: bg.minX, y: bg.maxY), end: CGPoint(x: bg.maxX, y: bg.minY), options: [])
// ánh sáng nhẹ phía trên
let shine = CGGradient(colorsSpace: cs, colors: [NSColor.white.withAlphaComponent(0.22).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(shine, startCenter: CGPoint(x: 360, y: 900), startRadius: 0, endCenter: CGPoint(x: 360, y: 900), endRadius: 620, options: [])
ctx.restoreGState()

// ba thẻ xếp chồng, nghiêng nhẹ
func card(_ r: CGRect, angle: CGFloat, fill: NSColor, shadow: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: r.midX, y: r.midY)
    ctx.rotate(by: angle * .pi / 180)
    let rr = CGRect(x: -r.width / 2, y: -r.height / 2, width: r.width, height: r.height)
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: shadow, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.addPath(CGPath(roundedRect: rr, cornerWidth: 48, cornerHeight: 48, transform: nil))
    ctx.setFillColor(fill.cgColor); ctx.fillPath()
    ctx.restoreGState()
}
card(CGRect(x: 300, y: 270, width: 440, height: 500), angle: -11, fill: NSColor.white.withAlphaComponent(0.38), shadow: 18)
card(CGRect(x: 300, y: 250, width: 440, height: 500), angle: 6, fill: NSColor.white.withAlphaComponent(0.62), shadow: 20)
let front = CGRect(x: 292, y: 222, width: 440, height: 520)
card(front, angle: 0, fill: .white, shadow: 30)

// kẹp giấy trên đầu thẻ trước
let clip = CGRect(x: front.midX - 95, y: front.maxY - 52, width: 190, height: 96)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: NSColor.black.withAlphaComponent(0.3).cgColor)
ctx.addPath(CGPath(roundedRect: clip, cornerWidth: 30, cornerHeight: 30, transform: nil))
ctx.setFillColor(NSColor(srgbRed: 0.17, green: 0.18, blue: 0.32, alpha: 1).cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.addPath(CGPath(roundedRect: CGRect(x: clip.midX - 38, y: clip.maxY - 46, width: 76, height: 26), cornerWidth: 13, cornerHeight: 13, transform: nil))
ctx.setFillColor(NSColor(srgbRed: 0.36, green: 0.30, blue: 0.98, alpha: 1).cgColor); ctx.fillPath()

// các dòng chữ trên thẻ, dòng đầu có màu (mục đang chọn)
let lines: [(CGFloat, CGFloat, NSColor)] = [
    (600, 300, NSColor(srgbRed: 0.36, green: 0.30, blue: 0.98, alpha: 1)),
    (520, 340, NSColor(white: 0.80, alpha: 1)),
    (440, 260, NSColor(white: 0.80, alpha: 1)),
    (360, 320, NSColor(white: 0.80, alpha: 1)),
]
for (y, w, c) in lines {
    ctx.addPath(CGPath(roundedRect: CGRect(x: front.minX + 60, y: y, width: w, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil))
    ctx.setFillColor(c.cgColor); ctx.fillPath()
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
