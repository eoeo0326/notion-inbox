#!/usr/bin/env swift  // 앱 아이콘 에셋 카탈로그를 만든다: swift scripts/make-icon.swift <AppIcon.xcassets 경로>
// 알림 배너는 .icns가 아니라 에셋 카탈로그의 아이콘을 쓰므로 actool에 넘길 형식으로 만든다.
import AppKit

func color(_ hex: UInt32) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1)
}

/// 서류함과 알림 점. 좌표는 1024 기준이고 원점은 왼쪽 아래다.
func draw() {
    let tile = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0x1E3A5F), ending: color(0x2F6690))!.draw(in: tile, angle: 90)

    let tray = NSBezierPath()
    tray.move(to: CGPoint(x: 270, y: 480))
    tray.line(to: CGPoint(x: 350, y: 690))
    tray.line(to: CGPoint(x: 674, y: 690))
    tray.line(to: CGPoint(x: 754, y: 480))
    tray.line(to: CGPoint(x: 754, y: 320))
    tray.line(to: CGPoint(x: 270, y: 320))
    tray.close()
    let slot = NSBezierPath()
    slot.move(to: CGPoint(x: 270, y: 480))
    slot.line(to: CGPoint(x: 410, y: 480))
    slot.curve(
        to: CGPoint(x: 614, y: 480), controlPoint1: CGPoint(x: 420, y: 385), controlPoint2: CGPoint(x: 604, y: 385))
    slot.line(to: CGPoint(x: 754, y: 480))
    NSColor.white.setStroke()
    for path in [tray, slot] {
        path.lineWidth = 52
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.stroke()
    }

    let dot = CGRect(x: 640, y: 610, width: 200, height: 200)
    color(0x2A5A82).setFill()
    NSBezierPath(ovalIn: dot.insetBy(dx: -34, dy: -34)).fill()
    color(0xFFB627).setFill()
    NSBezierPath(ovalIn: dot).fill()
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else { fatalError("usage: make-icon.swift <AppIcon.xcassets>") }
let set = URL(fileURLWithPath: CommandLine.arguments[1]).appending(path: "AppIcon.appiconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)@\(scale)x.png"
        try png(pixels: points * scale).write(to: set.appending(path: name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents).write(to: set.appending(path: "Contents.json"))
