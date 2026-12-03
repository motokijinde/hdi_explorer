// HDI Explorer のアプリアイコンを描いて AppIcon.icns を作る
// 使い方: cd Icon && swift make_icon.swift && iconutil -c icns AppIcon.iconset && rm -r AppIcon.iconset
import AppKit

func draw(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    let s = CGFloat(size) / 1024
    c.scaleBy(x: s, y: s)  // 以下は 1024 × 1024 で描く（左下が原点）

    func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    func linear(_ path: CGPath, _ colors: [UInt32], from p0: CGPoint, to p1: CGPoint) {
        c.saveGState()
        c.addPath(path)
        c.clip()
        let g = CGGradient(colorsSpace: nil, colors: colors.map { color($0) } as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    func shadow(_ blur: CGFloat, _ dy: CGFloat, _ alpha: CGFloat, _ body: () -> Void) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: color(0x000000, alpha))
        body()
        c.restoreGState()
    }

    /// フォルダ（中に書類が入っている）。左下が (x, y)、幅が w
    func folder(x fx: CGFloat, y fy: CGFloat, w: CGFloat) {
        let k = w / 300  // 幅 300 のときの大きさを基準にする
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: fx + x * k, y: fy + y * k, width: w * k, height: h * k)
        }
        let back = CGMutablePath()
        back.addPath(rounded(r(0, 0, 300, 220), 28 * k))
        back.addPath(rounded(r(0, 170, 130, 76), 22 * k))
        shadow(26 * k, -12 * k, 0.5) { c.addPath(back); c.setFillColor(color(0xF2A03D)); c.fillPath() }
        linear(back, [0xFFC46B, 0xF0952F], from: CGPoint(x: 0, y: fy + 246 * k), to: CGPoint(x: 0, y: fy))
        // 中の紙
        c.addPath(rounded(r(26, 60, 248, 170), 14 * k))
        c.setFillColor(color(0xFFFFFF))
        c.fillPath()
        for i in 0..<3 {
            c.addPath(rounded(r(54, 186 - CGFloat(i) * 30, i == 2 ? 110 : 190, 12), 6 * k))
            c.setFillColor(color(0x7B6CF0, 0.75))
            c.fillPath()
        }
        // 手前のフタ
        let front = rounded(r(0, 0, 300, 168), 28 * k)
        shadow(10 * k, -4 * k, 0.25) { c.addPath(front); c.setFillColor(color(0xFFB347)); c.fillPath() }
        linear(front, [0xFFD27F, 0xFFA733], from: CGPoint(x: 0, y: fy + 168 * k), to: CGPoint(x: 0, y: fy))
        c.addPath(rounded(r(14, 146, 272, 10), 5 * k))
        c.setFillColor(color(0xFFFFFF, 0.45))
        c.fillPath()
    }

    /// PC-98 っぽいベージュの四角いパソコン（緑のランプと溝つき）
    func pc(_ body: CGRect) {
        shadow(30, -16, 0.45) { c.addPath(rounded(body, 44)); c.setFillColor(color(0xD9D1BC)); c.fillPath() }
        linear(rounded(body, 44), [0xF2ECDC, 0xC9BFA6], from: CGPoint(x: 0, y: body.maxY), to: CGPoint(x: 0, y: body.minY))
        linear(rounded(CGRect(x: body.minX + 18, y: body.maxY - 70, width: body.width - 36, height: 50), 25),
               [0xFFFDF6, 0xEDE6D3], from: CGPoint(x: 0, y: body.maxY - 20), to: CGPoint(x: 0, y: body.maxY - 70))
        for i in 0..<3 {
            let y = body.minY + 60 + CGFloat(i) * 42
            c.addPath(rounded(CGRect(x: body.minX + 60, y: y, width: 300, height: 16), 8))
            c.setFillColor(color(0xA79C82))
            c.fillPath()
            c.addPath(rounded(CGRect(x: body.minX + 60, y: y - 4, width: 300, height: 6), 3))
            c.setFillColor(color(0xFFFFFF, 0.6))
            c.fillPath()
        }
        let led = CGRect(x: body.minX + 60, y: body.maxY - 150, width: 52, height: 52)
        c.saveGState()
        c.setShadow(offset: .zero, blur: 26, color: color(0x5CFF6A, 0.9))
        c.addEllipse(in: led)
        c.setFillColor(color(0x34D058))
        c.fillPath()
        c.restoreGState()
        c.addEllipse(in: led.insetBy(dx: 12, dy: 12).offsetBy(dx: -4, dy: 6))
        c.setFillColor(color(0xD8FFDC, 0.9))
        c.fillPath()
    }

    // 背景（macOS のアイコンの大きさ: 824 × 824 の角丸）。紫のグラデーション
    let bg = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    shadow(28, -12, 0.35) { c.addPath(bg); c.setFillColor(color(0x3B2F8F)); c.fillPath() }
    linear(bg, [0x8E7CFF, 0x5B45D6, 0x2E2373], from: CGPoint(x: 300, y: 924), to: CGPoint(x: 724, y: 100))

    pc(CGRect(x: 180, y: 440, width: 600, height: 340))
    folder(x: 470, y: 190, w: 380)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: "AppIcon.iconset")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: dir.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: dir.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
