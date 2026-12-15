import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}
func capsule(_ rect: CGRect) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
}
func icon(pixels: Int) throws -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = AffineTransform(scale: CGFloat(pixels) / 1024)
    (scale as NSAffineTransform).concat()
    let tile = NSBezierPath(roundedRect: CGRect(x: 77, y: 77, width: 870, height: 870),
                            xRadius: 195, yRadius: 195)
    NSGradient(colors: [rgb(0.26, 0.38, 0.48), rgb(0.09, 0.14, 0.24), rgb(0.035, 0.055, 0.09)])!
        .draw(in: tile, angle: -64)
    tile.lineWidth = 4
    rgb(0.62, 0.78, 0.90, 0.5).setStroke()
    tile.stroke()
    let pill = capsule(CGRect(x: 206, y: 366, width: 612, height: 284))
    NSGradient(colors: [rgb(0.90, 0.99, 1), rgb(0.38, 0.76, 0.81), rgb(0.10, 0.31, 0.43)])!
        .draw(in: pill, angle: -77)
    pill.lineWidth = 7
    rgb(0.80, 0.98, 1, 0.78).setStroke()
    pill.stroke()
    rgb(0.07, 0.18, 0.28, 0.78).setFill()
    capsule(CGRect(x: 269, y: 471, width: 296, height: 72)).fill()
    rgb(0.97, 1, 1).setFill()
    NSBezierPath(ovalIn: CGRect(x: 666, y: 462, width: 92, height: 92)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let suffix = factor == 1 ? "" : "@2x"
        try icon(pixels: size * factor).write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
