// SUPERSEDED: the app icon now comes from FanFic-icon.svg, which the user edits in Illustrator.
// Render it with ./render-icon.sh. This script drew the earlier versions and is kept for reference.
// Draws FanFic's app icon (1024x1024 PNG). Run from this folder:
//   swift make-icon.swift ../FicReader/Assets.xcassets/AppIcon.appiconset/AppIcon.png
// The chosen design (2026-12-21): an open book with curved pages and stacked page edges in dark
// Gryffindor red on white, with a gold bolt. Burgundy backgrounds looked shorter than Apple Books
// in the dock because of the light rim iOS adds along every icon's bottom edge.
import AppKit
func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
}
let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: CGFloat(size) / 100, y: -CGFloat(size) / 100)
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
ctx.setFillColor(hex(0xffffff)); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
let red: UInt32 = 0x7a1420, darker: UInt32 = 0x5e0e18, light: UInt32 = 0xa33a45
// One half of the book. sign 1 = left, -1 = right. drop moves a layer down for the page stack.
func half(_ sign: CGFloat, drop: CGFloat, inset: CGFloat) -> CGMutablePath {
    let path = CGMutablePath()
    let top: CGFloat = 30 + drop, bottom: CGFloat = 70 + drop, edge = 50 - (37 - inset) * sign
    path.move(to: p(50, top + 5))
    path.addCurve(to: p(edge, top), control1: p(50 - 8 * sign, top - 3), control2: p(50 - 24 * sign, top - 4))
    path.addLine(to: p(edge, bottom))
    path.addCurve(to: p(50, bottom + 5), control1: p(50 - 24 * sign, bottom - 4), control2: p(50 - 8 * sign, bottom - 3))
    path.closeSubpath()
    return path
}
// Cover underneath, then two page layers for the stack, then the top pages.
for sign in [CGFloat(1), -1] {
    ctx.addPath(half(sign, drop: 4.5, inset: -1.5)); ctx.setFillColor(hex(darker)); ctx.fillPath()
    ctx.addPath(half(sign, drop: 3, inset: 0)); ctx.setFillColor(hex(light)); ctx.fillPath()
    ctx.addPath(half(sign, drop: 1.5, inset: 0)); ctx.setFillColor(hex(0x8e1d2b)); ctx.fillPath()
    ctx.addPath(half(sign, drop: 0, inset: 0)); ctx.setFillColor(hex(sign > 0 ? red : 0x6c111b)); ctx.fillPath()
}
// Spine shadow.
ctx.setStrokeColor(hex(darker)); ctx.setLineWidth(1.2)
ctx.move(to: p(50, 35)); ctx.addLine(to: p(50, 75)); ctx.strokePath()
let bolt = CGMutablePath()
bolt.addLines(between: [p(58, 12), p(36, 50), p(49, 50), p(39, 88), p(66, 42), p(53, 42), p(64, 12)])
bolt.closeSubpath()
ctx.setLineJoin(.round); ctx.setLineWidth(2.5)
ctx.setFillColor(hex(0xe8b833)); ctx.setStrokeColor(hex(red))
ctx.addPath(bolt); ctx.drawPath(using: .fillStroke)
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
