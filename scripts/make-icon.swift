// Draws the Sufur logo: a USB cable bent into an S.
// Usage: swift scripts/make-icon.swift   (writes Resources/Sufur.icns and Resources/logo.png)
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}

/// All coordinates are on a 1024-point canvas with the origin at the bottom left.
func draw(_ c: CGContext, pixels: Int) {
    let small = pixels <= 32
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func gradient(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
        c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!,
                             start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    // Tile, on Apple's icon grid
    let tile = rounded(100, 100, 824, 824, 186)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024),
                blur: 24 * CGFloat(pixels) / 1024, color: color(0x000000, 0.3))
    c.addPath(tile); c.setFillColor(color(0x1557D6)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile); c.clip()
    gradient([color(0x46B4FF), color(0x1C6BF0), color(0x1238A8)],
             from: CGPoint(x: 330, y: 924), to: CGPoint(x: 690, y: 100))
    c.restoreGState()

    // Centre the drawing on the tile and enlarge it a little
    c.translateBy(x: 512, y: 512); c.scaleBy(x: 1.1, y: 1.1); c.translateBy(x: -535, y: -515)

    // Cable
    let top: CGFloat = 686, middle: CGFloat = 498, bottom: CGFloat = 310, r: CGFloat = 94
    let cable = CGMutablePath()
    cable.move(to: CGPoint(x: 560, y: top))
    cable.addLine(to: CGPoint(x: 400, y: top))
    cable.addArc(center: CGPoint(x: 400, y: top - r), radius: r, startAngle: .pi / 2, endAngle: .pi * 1.5, clockwise: false)
    cable.addLine(to: CGPoint(x: 624, y: middle))
    cable.addArc(center: CGPoint(x: 624, y: middle - r), radius: r, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
    cable.addLine(to: CGPoint(x: 330, y: bottom))
    c.setStrokeColor(color(0xFFFFFF)); c.setLineWidth(92); c.setLineCap(.round)
    c.addPath(cable); c.strokePath()

    // Plug: body, then the metal end with its two holes
    c.setFillColor(color(0xFFFFFF))
    c.addPath(rounded(500, top - 80, 150, 160, 34)); c.fillPath()
    c.setFillColor(color(0xBFE0FF))
    c.addPath(rounded(small ? 650 : 662, top - 58, 124, 116, 14)); c.fillPath()
    if !small {
        c.setFillColor(color(0x1C5FE0))
        c.addPath(rounded(712, top + 12, 34, 26, 5)); c.addPath(rounded(712, top - 38, 34, 26, 5)); c.fillPath()
    }
}

func png(_ pixels: Int, to path: String) throws {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c, pixels: pixels)
    let data = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: path))
}

let set = NSTemporaryDirectory() + "Sufur-\(getpid()).iconset"
try FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size, to: "\(set)/icon_\(size)x\(size).png")
    try png(size * 2, to: "\(set)/icon_\(size)x\(size)@2x.png")
}
try FileManager.default.createDirectory(atPath: "Resources", withIntermediateDirectories: true)
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set, "-o", "Resources/Sufur.icns"]
try tool.run()
tool.waitUntilExit()
try png(512, to: "Resources/logo.png")
try FileManager.default.removeItem(atPath: set)
exit(tool.terminationStatus)
