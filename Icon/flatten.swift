import AppKit
// Draws an image onto an opaque white 1024x1024 square, as app icons must have no transparency.
let src = NSImage(contentsOfFile: CommandLine.arguments[1])!
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
var rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
ctx.draw(src.cgImage(forProposedRect: &rect, context: nil, hints: nil)!, in: rect)
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
