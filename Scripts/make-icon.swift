import AppKit
import SwiftUI

/// Renders the app icon into an .iconset folder (argument 1).
@main
struct MakeIcon {
    static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func render(_ px: Int) -> Data {
        let s = CGFloat(px)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: s)
        c.scaleBy(x: 1, y: -1)

        func fill(_ path: CGPath, _ top: UInt32, _ bottom: UInt32) {
            c.saveGState()
            c.addPath(path)
            c.clip()
            let box = path.boundingBox
            let g = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
            c.restoreGState()
        }
        func stroke(_ path: Path, _ hex: UInt32, _ width: CGFloat) {
            c.setStrokeColor(color(hex))
            c.setLineWidth(width * s)
            c.setLineCap(.round)
            c.addPath(path.cgPath)
            c.strokePath()
        }

        let tile = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.098, dy: s * 0.098)
        fill(Path(roundedRect: tile, cornerRadius: tile.width * 0.225, style: .continuous).cgPath, 0xF7FBF2, 0xDCECD3)

        let box = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.17, dy: s * 0.17)
        if px < 64 { fill(Leaf.midrib(in: box, width: 0.07).cgPath, 0x2B7146, 0x2B7146) }
        fill(Leaf.blade(in: box).cgPath, 0x7CC46B, 0x4FA45C)
        fill(Leaf.shadedHalf(in: box).cgPath, 0x4C9F58, 0x2B7A48)
        if px >= 64 {
            stroke(Leaf.veins(in: box), 0xCBE8BE, 0.007)
            c.saveGState()
            c.addPath(Leaf.midrib(in: box, width: 0.042).cgPath)
            c.clip()
            let blend = CGGradient(colorsSpace: space, colors: [color(0x2B7146), color(0x8FD07F), color(0xE4F4DA)] as CFArray, locations: [0, 0.5, 1])!
            c.drawLinearGradient(blend, start: Leaf.spinePoint(-0.25, in: box), end: Leaf.spinePoint(0.3, in: box),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    }

    static func main() throws {
        let out = CommandLine.arguments[1]
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            try render(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size).png"))
            try render(size * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)@2x.png"))
        }
    }
}
