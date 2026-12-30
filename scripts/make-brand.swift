// Draws everything the app is recognised by from one figure: the icon, the logo, the local web
// pages' images and the disk image's background. Compiled together with the app's own
// `Guilloche.swift`, so the icon and the keys inside the app are engraved by the same code.
//
//   scripts/make-brand.sh
//
import AppKit
import SwiftUI

let paper: UInt32 = 0x17181B
let ink: UInt32 = 0xECEBE6

func color(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255, alpha: alpha
    )
}

func bitmap(_ width: Int, _ height: Int, points: NSSize, draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = points
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    draw(context.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let mark = Guilloche.brand
/// A finer weave, for the one place it is drawn large and pale.
let plateRings = [
    Guilloche.Ring(middle: 0.76, width: 0.2, waves: 24, strands: 12, scallop: 0.03, flip: 1),
    Guilloche.Ring(middle: 0.42, width: 0.15, waves: 24, strands: 8, scallop: 0.012, flip: 1),
]
let midRings = [Guilloche.Ring(middle: 0.68, width: 0.28, waves: 16, strands: 4, scallop: 0, flip: 1)]
let tinyRings = [Guilloche.Ring(middle: 0.68, width: 0.3, waves: 8, strands: 2, scallop: 0, flip: 1)]

func engrave(_ rings: [Guilloche.Ring], in rect: CGRect, lineWidth: Double, color: CGColor, on context: CGContext) {
    context.setStrokeColor(color)
    context.setLineWidth(lineWidth)
    for ring in rings {
        for strand in 0..<ring.strands {
            context.addPath(mark.path(ring, phase: Double(strand) / Double(ring.strands), in: rect).cgPath)
            context.strokePath()
        }
    }
}

/// The icon at one pixel size. The lattice thins out as the icon shrinks, so it stays a figure
/// rather than turning into a grey disc.
func icon(_ pixels: Int, flattened: Bool = false) -> NSBitmapImageRep {
    bitmap(pixels, pixels, points: NSSize(width: 1024, height: 1024)) { context in
        if flattened {
            context.setFillColor(color(0xFFFFFF))
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        }
        let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: plate).cgPath
        context.addPath(shape)
        context.setFillColor(color(paper))
        context.fillPath()
        context.addPath(RoundedRectangle(cornerRadius: 183, style: .continuous).path(in: plate.insetBy(dx: 2, dy: 2)).cgPath)
        context.setStrokeColor(color(0xFFFFFF, 0.1))
        context.setLineWidth(4)
        context.strokePath()
        let onePixel = 1024 / Double(pixels)
        if pixels >= 200 {
            engrave(mark.rings, in: plate.insetBy(dx: 96, dy: 96), lineWidth: max(4.6, onePixel * 0.8), color: color(ink), on: context)
        } else if pixels >= 48 {
            engrave(midRings, in: plate.insetBy(dx: 100, dy: 100), lineWidth: max(9, onePixel * 0.7), color: color(ink), on: context)
        } else {
            engrave(tinyRings, in: plate.insetBy(dx: 90, dy: 90), lineWidth: onePixel * (pixels < 24 ? 0.6 : 0.95), color: color(ink), on: context)
        }
    }
}

func write(_ rep: NSBitmapImageRep, _ path: String) throws {
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// The installer window: two places for icons, a hairline arrow between them, and one sentence in
/// each of the app's languages. Icon positions match `make-dmg.sh`.
func background(scale: Int) -> NSBitmapImageRep {
    let size = NSSize(width: 600, height: 400)
    return bitmap(600 * scale, 400 * scale, points: size) { context in
        context.setFillColor(color(0xFAFAF8))
        context.fill(CGRect(origin: .zero, size: size))
        engrave(plateRings, in: CGRect(x: 60, y: -30, width: 480, height: 480), lineWidth: 0.4, color: color(paper, 0.07), on: context)

        let y = 400.0 - 190
        context.setStrokeColor(color(paper, 0.55))
        context.setLineWidth(1)
        context.move(to: CGPoint(x: 252, y: y)); context.addLine(to: CGPoint(x: 348, y: y))
        context.move(to: CGPoint(x: 341, y: y + 7)); context.addLine(to: CGPoint(x: 348, y: y))
        context.addLine(to: CGPoint(x: 341, y: y - 7))
        context.strokePath()

        func text(_ string: String, top: Double, size: Double, weight: NSFont.Weight, alpha: Double) {
            let line = NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: NSColor(cgColor: color(paper, alpha))!,
            ])
            line.draw(at: NSPoint(x: (600 - line.size().width) / 2, y: 400 - top - line.size().height))
        }
        text("OpenImzo", top: 38, size: 20, weight: .semibold, alpha: 1)
        text("Перетащите OpenImzo в папку Applications", top: 306, size: 12, weight: .regular, alpha: 0.66)
        text("OpenImzo ilovasini Applications jildiga torting", top: 326, size: 12, weight: .regular, alpha: 0.66)
        text("Drag OpenImzo into your Applications folder", top: 346, size: 12, weight: .regular, alpha: 0.66)
    }
}

let iconset = CommandLine.arguments[1]
for points in [16, 32, 128, 256, 512] {
    try write(icon(points), "\(iconset)/icon_\(points)x\(points).png")
    try write(icon(points * 2), "\(iconset)/icon_\(points)x\(points)@2x.png")
}
try write(icon(1254), "brand/logo.png")
try write(icon(1254, flattened: true), "brand/logo-flattened.png")
let pages = "crates/openimzo-server/resources/html"
try write(icon(256), "\(pages)/icon.png")
try write(icon(512), "\(pages)/openimzo-logo.png")

// An .ico is a six-byte header, one sixteen-byte entry per image, then the images, which may be PNG.
let favicons = [16, 32, 48].map { size in (size, icon(size).representation(using: .png, properties: [:])!) }
var ico = Data([0, 0, 1, 0, UInt8(favicons.count), 0])
var offset = 6 + 16 * favicons.count
func little(_ value: Int, bytes: Int) -> [UInt8] { (0..<bytes).map { UInt8(value >> ($0 * 8) & 0xFF) } }
for (size, png) in favicons {
    ico.append(contentsOf: [UInt8(size), UInt8(size), 0, 0, 1, 0, 32, 0] + little(png.count, bytes: 4) + little(offset, bytes: 4))
    offset += png.count
}
for (_, png) in favicons { ico.append(png) }
try ico.write(to: URL(fileURLWithPath: "\(pages)/favicon.ico"))

// Two resolutions in one TIFF is how a disk image gets a Retina background.
try NSBitmapImageRep.representationOfImageReps(
    in: [background(scale: 1), background(scale: 2)], using: .tiff,
    properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue]
)!.write(to: URL(fileURLWithPath: "brand/dmg-background.tiff"))
