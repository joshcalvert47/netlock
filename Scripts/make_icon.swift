#!/usr/bin/env swift
// Renders Netlock's app icon: shield + padlock on a deep indigo gradient.
// Produces the three appearances the asset catalog expects (any, dark, tinted).
// Usage: swift Scripts/make_icon.swift IOS/Netlock/Assets.xcassets/AppIcon.appiconset

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let side: CGFloat = 1024
let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1
                 ? CommandLine.arguments[1]
                 : "IOS/Netlock/Assets.xcassets/AppIcon.appiconset")

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    // A gradient needs at least two stops; a single colour is a solid fill.
    let stops = colors.count == 1 ? [colors[0], colors[0]] : colors
    return CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                      colors: stops as CFArray,
                      locations: nil)!
}

// Shield outline in normalised coordinates (origin bottom-left, y up).
func shieldPath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0.255, y: 0.795))
    p.addCurve(to: CGPoint(x: 0.335, y: 0.860),
               control1: CGPoint(x: 0.255, y: 0.855),
               control2: CGPoint(x: 0.295, y: 0.860))
    p.addLine(to: CGPoint(x: 0.665, y: 0.860))
    p.addCurve(to: CGPoint(x: 0.745, y: 0.795),
               control1: CGPoint(x: 0.705, y: 0.860),
               control2: CGPoint(x: 0.745, y: 0.855))
    p.addLine(to: CGPoint(x: 0.745, y: 0.470))
    p.addCurve(to: CGPoint(x: 0.500, y: 0.140),
               control1: CGPoint(x: 0.745, y: 0.300),
               control2: CGPoint(x: 0.615, y: 0.195))
    p.addCurve(to: CGPoint(x: 0.255, y: 0.470),
               control1: CGPoint(x: 0.385, y: 0.195),
               control2: CGPoint(x: 0.255, y: 0.300))
    p.closeSubpath()
    return p
}

func roundedRect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
           cornerWidth: r, cornerHeight: r, transform: nil)
}

func render(_ ctx: CGContext, background: [CGColor], shield: [CGColor], keyColor: CGColor,
            glow: Bool) {
    let full = CGRect(x: 0, y: 0, width: side, height: side)
    ctx.saveGState()
    ctx.clip(to: full)

    ctx.drawLinearGradient(gradient(background),
                           start: CGPoint(x: 0, y: side),
                           end: CGPoint(x: side, y: 0),
                           options: [])

    if glow {
        let center = CGPoint(x: side / 2, y: side * 0.68)
        let glowColors = [CGColor(srgbRed: 0.30, green: 0.65, blue: 1.0, alpha: 0.35),
                          CGColor(srgbRed: 0.30, green: 0.65, blue: 1.0, alpha: 0.0)]
        ctx.drawRadialGradient(gradient(glowColors),
                               startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: side * 0.55,
                               options: [])
    }

    ctx.saveGState()
    ctx.translateBy(x: 0, y: 0)
    ctx.scaleBy(x: side, y: side)

    let outline = shieldPath()
    // Drop shadow to lift the shield off the background.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -0.012),
                  blur: 0.045 * side,
                  color: CGColor(srgbRed: 0.01, green: 0.02, blue: 0.06, alpha: 0.55))
    ctx.addPath(outline)
    ctx.setFillColor(shield[0])
    ctx.fillPath()
    ctx.restoreGState()

    // Shield fill, clipped so the gradient stays inside the outline.
    ctx.saveGState()
    ctx.addPath(outline)
    ctx.clip()
    ctx.drawLinearGradient(gradient(shield),
                           start: CGPoint(x: 0.30, y: 0.88),
                           end: CGPoint(x: 0.70, y: 0.14),
                           options: [])
    ctx.restoreGState()

    // Padlock: body, then shackle stroke with round caps.
    let bodyW: CGFloat = 0.196, bodyH: CGFloat = 0.146
    let bodyX = 0.5 - bodyW / 2, bodyY: CGFloat = 0.362
    ctx.addPath(roundedRect(x: bodyX, y: bodyY, w: bodyW, h: bodyH, r: 0.040))
    ctx.setFillColor(keyColor)
    ctx.fillPath()

    let shackleR: CGFloat = 0.068
    let shackle = CGMutablePath()
    shackle.move(to: CGPoint(x: 0.5 - shackleR, y: bodyY + bodyH - 0.006))
    shackle.addLine(to: CGPoint(x: 0.5 - shackleR, y: bodyY + bodyH + 0.030))
    shackle.addArc(center: CGPoint(x: 0.5, y: bodyY + bodyH + 0.030),
                   radius: shackleR, startAngle: .pi, endAngle: 0,
                   clockwise: true)
    shackle.addLine(to: CGPoint(x: 0.5 + shackleR, y: bodyY + bodyH - 0.006))
    ctx.addPath(shackle)
    ctx.setStrokeColor(keyColor)
    ctx.setLineWidth(0.033)
    ctx.setLineCap(.round)
    ctx.strokePath()

    ctx.restoreGState()
    ctx.restoreGState()
}

func write(_ name: String, background: [CGColor], shield: [CGColor], key: CGColor,
           glow: Bool) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGImageAlphaInfo.noneSkipLast.rawValue
    guard let ctx = CGContext(data: nil, width: Int(side), height: Int(side),
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: info) else {
        fatalError("could not create bitmap context")
    }
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high
    render(ctx, background: background, shield: shield, keyColor: key, glow: glow)

    guard let image = ctx.makeImage() else { fatalError("could not make image") }
    let url = outDir.appendingPathComponent(name)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("could not create destination for \(name)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(name)") }
    print("wrote \(url.path)")
}

write("AppIcon.png",
      background: [rgb(0x1B2E6B), rgb(0x070B17)],
      shield: [rgb(0xFFFFFF), rgb(0xD9E4F7)],
      key: rgb(0x0D1B33),
      glow: true)

write("AppIcon-Dark.png",
      background: [rgb(0x141C2E), rgb(0x03050A)],
      shield: [rgb(0xFFFFFF), rgb(0xE3EAF6)],
      key: rgb(0x0A1120),
      glow: false)

write("AppIcon-Tinted.png",
      background: [rgb(0x000000)],
      shield: [rgb(0xFFFFFF)],
      key: rgb(0x000000),
      glow: false)
