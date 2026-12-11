#!/usr/bin/env swift
// Paper's original vector-drawn icon. No third-party artwork or fonts.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.translateBy(x: 0, y: 1024); context.scaleBy(x: 1, y: -1)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: colorSpace, components: [r, g, b, a])! }
let background = CGGradient(colorsSpace: colorSpace, colors: [color(0.24, 0.25, 0.26), color(0.10, 0.11, 0.12)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(background, start: CGPoint(x: 200, y: 0), end: CGPoint(x: 800, y: 1024), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
context.saveGState()
context.translateBy(x: 510, y: 526); context.rotate(by: -0.07)
context.setFillColor(color(0.66, 0.66, 0.64))
context.addPath(CGPath(roundedRect: CGRect(x: -270, y: -320, width: 540, height: 650), cornerWidth: 32, cornerHeight: 32, transform: nil)); context.fillPath()
context.restoreGState()
let page = CGMutablePath()
page.move(to: CGPoint(x: 288, y: 178)); page.addLine(to: CGPoint(x: 626, y: 178)); page.addLine(to: CGPoint(x: 774, y: 326)); page.addLine(to: CGPoint(x: 774, y: 797)); page.addQuadCurve(to: CGPoint(x: 742, y: 829), control: CGPoint(x: 774, y: 829)); page.addLine(to: CGPoint(x: 288, y: 829)); page.addQuadCurve(to: CGPoint(x: 256, y: 797), control: CGPoint(x: 256, y: 829)); page.addLine(to: CGPoint(x: 256, y: 210)); page.addQuadCurve(to: CGPoint(x: 288, y: 178), control: CGPoint(x: 256, y: 178)); page.closeSubpath()
context.saveGState(); context.setShadow(offset: CGSize(width: 0, height: 12), blur: 30, color: color(0, 0, 0, 0.28)); context.addPath(page); context.setFillColor(color(0.97, 0.96, 0.93)); context.fillPath(); context.restoreGState()
let fold = CGMutablePath(); fold.move(to: CGPoint(x: 626, y: 178)); fold.addLine(to: CGPoint(x: 626, y: 294)); fold.addQuadCurve(to: CGPoint(x: 658, y: 326), control: CGPoint(x: 626, y: 326)); fold.addLine(to: CGPoint(x: 774, y: 326)); fold.closeSubpath()
context.addPath(fold); context.setFillColor(color(0.76, 0.76, 0.73)); context.fillPath()
// One gently emphasized line expresses following the spoken text.
context.setFillColor(color(0.84, 0.84, 0.80)); context.addPath(CGPath(roundedRect: CGRect(x: 324, y: 477, width: 382, height: 65), cornerWidth: 12, cornerHeight: 12, transform: nil)); context.fillPath()
context.setStrokeColor(color(0.24, 0.25, 0.24)); context.setLineWidth(16); context.setLineCap(.round)
for (y, end) in [(407.0, 685.0), (510, 685), (613, 685), (716, 570)] {
    context.move(to: CGPoint(x: 348, y: y)); context.addLine(to: CGPoint(x: end, y: y)); context.strokePath()
}
let output = CommandLine.arguments.dropFirst().first ?? "App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: output) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
print("Rendered Paper icon: 1024 × 1024, opaque RGB")
