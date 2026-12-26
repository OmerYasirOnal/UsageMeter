import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The 1280x640 link preview image. args: icon.png dashboard.png out.png

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func load(_ path: String) -> CGImage {
    CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!, 0, nil)!
}
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

let arguments = CommandLine.arguments
let context = CGContext(data: nil, width: 1280, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(color(0.985, 0.978, 0.996))
context.fill(CGRect(x: 0, y: 0, width: 1280, height: 640))
context.interpolationQuality = .high

/// `top` is measured from the top edge.
func text(_ string: String, _ x: CGFloat, top: CGFloat, size: CGFloat, font: String, _ ink: CGColor) {
    let attributes = [kCTFontAttributeName: CTFontCreateWithName(font as CFString, size, nil),
                      kCTForegroundColorAttributeName: ink] as CFDictionary
    context.textPosition = CGPoint(x: x, y: 640 - top - size)
    CTLineDraw(CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes)!), context)
}

context.draw(load(arguments[1]), in: CGRect(x: 56, y: 640 - 56 - 72, width: 72, height: 72))
let ink = color(0.11, 0.09, 0.14), grey = color(0.36, 0.33, 0.42)
text("UsageMeter", 140, top: 75, size: 30, font: "HelveticaNeue-Bold", ink)
text("Know what’s left.", 64, top: 200, size: 52, font: "HelveticaNeue-Bold", ink)
text("See where it went.", 64, top: 264, size: 52, font: "HelveticaNeue-Bold", ink)
text("Claude Code and Codex limits", 64, top: 364, size: 27, font: "HelveticaNeue", grey)
text("and tokens. Free Mac app.", 64, top: 400, size: 27, font: "HelveticaNeue", grey)

// The dashboard runs off the right and bottom edges.
let shot = load(arguments[2])
let width: CGFloat = 960, height = width * CGFloat(shot.height) / CGFloat(shot.width)
let frame = CGRect(x: 560, y: 640 - 70 - height, width: width, height: height)
let outline = CGPath(roundedRect: frame, cornerWidth: 14, cornerHeight: 14, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -16), blur: 48, color: color(0.18, 0.08, 0.35, 0.35))
context.addPath(outline)
context.setFillColor(color(1, 1, 1))
context.fillPath()
context.restoreGState()
context.addPath(outline)
context.clip()
context.draw(shot, in: frame)

let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: arguments[3]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
CGImageDestinationFinalize(destination)
