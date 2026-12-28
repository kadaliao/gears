// Draws the app icon: two meshed gears on machine-tool green, as on the store page.
//
//     swift scripts/make-icon.swift
//
// Writes every size into App/Assets.xcassets/AppIcon.appiconset.
import AppKit

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// `phase` is where the first tooth points, in radians. Lengths are in modules; the pitch radius is teeth / 2.
func gear(teeth: Int, module: CGFloat, at centre: CGPoint, phase: CGFloat) -> CGPath {
    let pitch = CGFloat(teeth) / 2
    let profile: [(CGFloat, CGFloat)] = [(pitch - 1.15, 0.98), (pitch, 0.70), (pitch + 0.90, 0.48)]
    let path = CGMutablePath()
    for tooth in 0..<teeth {
        let middle = phase + 2 * .pi * CGFloat(tooth) / CGFloat(teeth)
        for (radius, half, side) in profile.map({ ($0.0, $0.1, CGFloat(-1)) }) + profile.reversed().map({ ($0.0, $0.1, 1) }) {
            let angle = middle + side * half / radius
            let point = CGPoint(x: centre.x + cos(angle) * radius * module, y: centre.y + sin(angle) * radius * module)
            path.isEmpty ? path.move(to: point) : path.addLine(to: point)
        }
    }
    path.closeSubpath()
    return path
}

func draw(_ c: CGContext) {
    // On Apple's 1024 grid: an 824 square, 100 in from every side.
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: color(0, 0.3))
    c.addPath(plate); c.setFillColor(color(0x9CC3AF)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(plate); c.clip()
    let shine = CGGradient(colorsSpace: nil, colors: [color(0xB4D5C4), color(0x86B09B)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(shine, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

    let module: CGFloat = 33
    let big = (teeth: 14, centre: CGPoint(x: 410, y: 462)), small = (teeth: 9, angle: CGFloat.pi * 0.222)
    let reach = CGFloat(big.teeth + small.teeth) / 2 * module
    let smallCentre = CGPoint(x: big.centre.x + cos(small.angle) * reach, y: big.centre.y + sin(small.angle) * reach)
    // The big gear has a tooth on the line between the two; the small one has a gap there.
    let shapes: [(CGPath, CGPoint, CGFloat, UInt32, UInt32, UInt32)] = [
        (gear(teeth: big.teeth, module: module, at: big.centre, phase: small.angle), big.centre, 84, 0xEDB93A, 0xB58114, 0x1F4F43),
        (gear(teeth: small.teeth, module: module, at: smallCentre, phase: small.angle + .pi + .pi / CGFloat(small.teeth)), smallCentre, 46, 0xF1F6F3, 0xA5B9AE, 0x1F4F43),
    ]
    let depth: CGFloat = 20
    for (path, _, _, _, side, _) in shapes {
        var down = CGAffineTransform(translationX: 0, y: -depth - 16)
        c.addPath(path.copy(using: &down)!); c.setFillColor(color(0x12362C, 0.18)); c.fillPath()
        for step in stride(from: depth, through: 0, by: -1) {
            var move = CGAffineTransform(translationX: 0, y: -step)
            c.addPath(path.copy(using: &move)!); c.setFillColor(color(side)); c.fillPath()
        }
    }
    for (path, centre, hole, face, side, inside) in shapes {
        c.addPath(path); c.setFillColor(color(face)); c.fillPath()
        c.setFillColor(color(side)); c.fillEllipse(in: CGRect(x: centre.x - hole, y: centre.y - hole, width: 2 * hole, height: 2 * hole))
        c.setFillColor(color(inside)); c.fillEllipse(in: CGRect(x: centre.x - hole, y: centre.y - hole - 8, width: 2 * hole, height: 2 * hole - 8))
    }
    c.restoreGState()
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)\(scale == 2 ? "@2x" : "").png"
        let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw(c)
        try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: folder.appendingPathComponent("Contents.json"))
