#!/usr/bin/env swift

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Iconset Specification

struct IconSlot {
    let filename: String
    let pixelSize: Int
    let icnsOSType: String
}

private let iconSlots: [IconSlot] = [
    IconSlot(filename: "icon_16x16.png", pixelSize: 16, icnsOSType: "icp4"),
    IconSlot(filename: "icon_16x16@2x.png", pixelSize: 32, icnsOSType: "ic11"),
    IconSlot(filename: "icon_32x32.png", pixelSize: 32, icnsOSType: "icp5"),
    IconSlot(filename: "icon_32x32@2x.png", pixelSize: 64, icnsOSType: "ic12"),
    IconSlot(filename: "icon_128x128.png", pixelSize: 128, icnsOSType: "ic07"),
    IconSlot(filename: "icon_128x128@2x.png", pixelSize: 256, icnsOSType: "ic13"),
    IconSlot(filename: "icon_256x256.png", pixelSize: 256, icnsOSType: "ic08"),
    IconSlot(filename: "icon_256x256@2x.png", pixelSize: 512, icnsOSType: "ic14"),
    IconSlot(filename: "icon_512x512.png", pixelSize: 512, icnsOSType: "ic09"),
    IconSlot(filename: "icon_512x512@2x.png", pixelSize: 1024, icnsOSType: "ic10"),
]

// MARK: - Color Helpers

private func srgbColor(
    _ r: CGFloat,
    _ g: CGFloat,
    _ b: CGFloat,
    _ a: CGFloat = 1.0,
    in space: CGColorSpace
) -> CGColor {
    CGColor(colorSpace: space, components: [r / 255.0, g / 255.0, b / 255.0, a])!
}

private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

private func lerpRGB(
    _ c0: (CGFloat, CGFloat, CGFloat),
    _ c1: (CGFloat, CGFloat, CGFloat),
    _ t: CGFloat
) -> (CGFloat, CGFloat, CGFloat) {
    (lerp(c0.0, c1.0, t), lerp(c0.1, c1.1, t), lerp(c0.2, c1.2, t))
}

private func gaugeColor(at t: CGFloat, in space: CGColorSpace) -> CGColor {
    let clamped = max(0, min(1, t))
    // Smooth thermal progression: Cyan (#22D3EE) -> Teal (#2DD4BF) -> Amber (#F59E0B) -> Coral (#F43F5E)
    let stops: [(CGFloat, (CGFloat, CGFloat, CGFloat))] = [
        (0.00, (34, 211, 238)),
        (0.35, (45, 212, 191)),
        (0.70, (245, 158, 11)),
        (1.00, (244, 63, 94)),
    ]

    for index in 0..<(stops.count - 1) {
        let (t0, c0) = stops[index]
        let (t1, c1) = stops[index + 1]
        if clamped <= t1 {
            let localT = (clamped - t0) / max(0.0001, t1 - t0)
            let (r, g, b) = lerpRGB(c0, c1, localT)
            return srgbColor(r, g, b, 1.0, in: space)
        }
    }
    let last = stops[stops.count - 1].1
    return srgbColor(last.0, last.1, last.2, 1.0, in: space)
}

// MARK: - Continuous macOS Squircle Path

/// Builds a smooth continuous-corner rounded square (Apple squircle approximation)
/// inside `rect` with nominal corner radius `radius`.
private func makeContinuousSquirclePath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let minX = rect.minX
    let maxX = rect.maxX
    let minY = rect.minY
    let maxY = rect.maxY

    // Continuous corner overhang factor (~1.286x nominal radius gives smooth G2-like corners)
    let maxR = min(rect.width, rect.height) * 0.45
    let r = min(cornerRadius, maxR)
    let d = min(r * 1.286, min(rect.width, rect.height) * 0.5)
    let k = r * 0.5522847498 // circular handle baseline scaled for continuous transition
    let lead = d - r * 0.62
    let inner = r * 0.24

    // Start on bottom edge, moving counter-clockwise (in CG Y-up coordinates)
    path.move(to: CGPoint(x: minX + d, y: minY))

    // Bottom edge -> Bottom-right corner
    path.addLine(to: CGPoint(x: maxX - d, y: minY))
    path.addCurve(
        to: CGPoint(x: maxX - inner, y: minY + inner),
        control1: CGPoint(x: maxX - d + lead, y: minY),
        control2: CGPoint(x: maxX - inner - k * 0.42, y: minY + inner * 0.15)
    )
    path.addCurve(
        to: CGPoint(x: maxX, y: minY + d),
        control1: CGPoint(x: maxX - inner * 0.15, y: minY + inner + k * 0.42),
        control2: CGPoint(x: maxX, y: minY + d - lead)
    )

    // Right edge -> Top-right corner
    path.addLine(to: CGPoint(x: maxX, y: maxY - d))
    path.addCurve(
        to: CGPoint(x: maxX - inner, y: maxY - inner),
        control1: CGPoint(x: maxX, y: maxY - d + lead),
        control2: CGPoint(x: maxX - inner * 0.15, y: maxY - inner - k * 0.42)
    )
    path.addCurve(
        to: CGPoint(x: maxX - d, y: maxY),
        control1: CGPoint(x: maxX - inner - k * 0.42, y: maxY - inner * 0.15),
        control2: CGPoint(x: maxX - d + lead, y: maxY)
    )

    // Top edge -> Top-left corner
    path.addLine(to: CGPoint(x: minX + d, y: maxY))
    path.addCurve(
        to: CGPoint(x: minX + inner, y: maxY - inner),
        control1: CGPoint(x: minX + d - lead, y: maxY),
        control2: CGPoint(x: minX + inner + k * 0.42, y: maxY - inner * 0.15)
    )
    path.addCurve(
        to: CGPoint(x: minX, y: maxY - d),
        control1: CGPoint(x: minX + inner * 0.15, y: maxY - inner - k * 0.42),
        control2: CGPoint(x: minX, y: maxY - d + lead)
    )

    // Left edge -> Bottom-left corner
    path.addLine(to: CGPoint(x: minX, y: minY + d))
    path.addCurve(
        to: CGPoint(x: minX + inner, y: minY + inner),
        control1: CGPoint(x: minX, y: minY + d - lead),
        control2: CGPoint(x: minX + inner * 0.15, y: minY + inner + k * 0.42)
    )
    path.addCurve(
        to: CGPoint(x: minX + d, y: minY),
        control1: CGPoint(x: minX + inner + k * 0.42, y: minY + inner * 0.15),
        control2: CGPoint(x: minX + d - lead, y: minY)
    )

    path.closeSubpath()
    return path
}

// MARK: - Icon Rendering (Canonical 1024x1024 Design Space)

private func renderIcon(pixelSize: Int) -> CGImage? {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
        return nil
    }

    let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    ) else {
        return nil
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Scale 1024x1024 canonical canvas to target pixel dimensions
    let scale = CGFloat(pixelSize) / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    let isMicro = pixelSize <= 32
    let isSmall = pixelSize <= 64

    // macOS squircle silhouette (~82.4% of 1024 = 844x844, corner radius ~22.5% of 844 = 190)
    let squircleSize: CGFloat = 844.0
    let originOffset = (1024.0 - squircleSize) * 0.5 // 90.0
    let squircleRect = CGRect(x: originOffset, y: originOffset, width: squircleSize, height: squircleSize)
    let cornerRadius = squircleSize * 0.225 // ~189.9
    let squirclePath = makeContinuousSquirclePath(in: squircleRect, cornerRadius: cornerRadius)

    // 1. Subtle drop shadow under squircle (omitted at micro sizes to preserve sharp edges)
    if !isMicro {
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -18),
            blur: 32,
            color: srgbColor(2, 6, 16, 0.55, in: colorSpace)
        )
        ctx.addPath(squirclePath)
        ctx.setFillColor(srgbColor(11, 18, 32, 1.0, in: colorSpace))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // 2. Clipped squircle background: deep slate-navy gradient (#0B1220 -> #18263D) + subtle core glow
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    if let bgGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            srgbColor(24, 38, 61, 1.0, in: colorSpace), // #18263D top
            srgbColor(15, 25, 44, 1.0, in: colorSpace), // mid slate
            srgbColor(11, 18, 32, 1.0, in: colorSpace), // #0B1220 bottom
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    ) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: 512, y: squircleRect.maxY),
            end: CGPoint(x: 512, y: squircleRect.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Subtle atmospheric radial glow behind gauge
    if let radialGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            srgbColor(34, 211, 238, 0.14, in: colorSpace),
            srgbColor(56, 189, 248, 0.04, in: colorSpace),
            srgbColor(11, 18, 32, 0.0, in: colorSpace),
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    ) {
        ctx.drawRadialGradient(
            radialGlow,
            startCenter: CGPoint(x: 512, y: 530),
            startRadius: 20,
            endCenter: CGPoint(x: 512, y: 530),
            endRadius: 430,
            options: []
        )
    }

    // Subtle grid/radar ring inside background for depth (only >= 128px)
    if !isSmall {
        ctx.setStrokeColor(srgbColor(148, 163, 184, 0.07, in: colorSpace))
        ctx.setLineWidth(3.0)
        ctx.strokeEllipse(in: CGRect(x: 512 - 340, y: 512 - 340, width: 680, height: 680))
    }

    ctx.restoreGState()

    // 3. Outer & inner rim highlight on squircle silhouette
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(srgbColor(148, 197, 255, isMicro ? 0.24 : 0.20, in: colorSpace))
    ctx.setLineWidth(isMicro ? 24.0 : 8.0)
    ctx.strokePath()
    ctx.restoreGState()

    if !isMicro {
        let insetRect = squircleRect.insetBy(dx: 5, dy: 5)
        let innerPath = makeContinuousSquirclePath(in: insetRect, cornerRadius: cornerRadius - 5)
        ctx.saveGState()
        ctx.addPath(innerPath)
        ctx.setStrokeColor(srgbColor(255, 255, 255, 0.08, in: colorSpace))
        ctx.setLineWidth(3.0)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 4. Thermal / System Arc Gauge
    let center = CGPoint(x: 512, y: 506)
    let gaugeRadius: CGFloat = isMicro ? 276.0 : 272.0
    let gaugeStrokeWidth: CGFloat = isMicro ? 76.0 : (isSmall ? 50.0 : 42.0)

    // Sweep 264 degrees from bottom-left (222°) clockwise across top (90°) to bottom-right (-42°)
    let startDeg: CGFloat = 222.0
    let totalSweepDeg: CGFloat = 264.0

    // Recessed gauge track
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineWidth(gaugeStrokeWidth)
    ctx.setStrokeColor(srgbColor(30, 48, 78, 0.85, in: colorSpace))
    let trackSteps = 90
    ctx.beginPath()
    for step in 0...trackSteps {
        let t = CGFloat(step) / CGFloat(trackSteps)
        let angle = (startDeg - t * totalSweepDeg) * .pi / 180.0
        let pt = CGPoint(x: center.x + gaugeRadius * cos(angle), y: center.y + gaugeRadius * sin(angle))
        if step == 0 {
            ctx.move(to: pt)
        } else {
            ctx.addLine(to: pt)
        }
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Tick marks around the outer gauge perimeter (subtle at >= 64px)
    if !isMicro {
        let tickCount = isSmall ? 9 : 19
        let tickInner = gaugeRadius + gaugeStrokeWidth * 0.68
        let tickOuter = tickInner + (isSmall ? 24.0 : 22.0)
        for idx in 0..<tickCount {
            let t = CGFloat(idx) / CGFloat(tickCount - 1)
            let angle = (startDeg - t * totalSweepDeg) * .pi / 180.0
            let isMajor = idx % (isSmall ? 2 : 3) == 0
            let len = isMajor ? tickOuter : (tickInner + 13.0)
            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.setLineWidth(isMajor ? (isSmall ? 10.0 : 6.0) : 3.5)
            let tickAlpha: CGFloat = isMajor ? 0.48 : 0.22
            ctx.setStrokeColor(srgbColor(186, 230, 253, tickAlpha, in: colorSpace))
            ctx.move(to: CGPoint(x: center.x + tickInner * cos(angle), y: center.y + tickInner * sin(angle)))
            ctx.addLine(to: CGPoint(x: center.x + len * cos(angle), y: center.y + len * sin(angle)))
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    // Active thermal gradient arc (~78% of full sweep for dynamic live-gauge feel, or full arc with accent)
    let activeSweepFraction: CGFloat = 0.80
    let gradientSteps = 180
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineWidth(gaugeStrokeWidth)
    for step in 0..<gradientSteps {
        let t0 = CGFloat(step) / CGFloat(gradientSteps) * activeSweepFraction
        let t1 = CGFloat(step + 1) / CGFloat(gradientSteps) * activeSweepFraction
        let a0 = (startDeg - t0 * totalSweepDeg) * .pi / 180.0
        let a1 = (startDeg - t1 * totalSweepDeg) * .pi / 180.0
        let p0 = CGPoint(x: center.x + gaugeRadius * cos(a0), y: center.y + gaugeRadius * sin(a0))
        let p1 = CGPoint(x: center.x + gaugeRadius * cos(a1), y: center.y + gaugeRadius * sin(a1))
        let midColorT = ((t0 + t1) * 0.5) / activeSweepFraction
        ctx.setStrokeColor(gaugeColor(at: midColorT, in: colorSpace))
        ctx.beginPath()
        ctx.move(to: p0)
        ctx.addLine(to: p1)
        ctx.strokePath()
    }
    ctx.restoreGState()

    // Crisp glowing indicator dot at the active gauge tip
    let tipAngle = (startDeg - activeSweepFraction * totalSweepDeg) * .pi / 180.0
    let tipPoint = CGPoint(x: center.x + gaugeRadius * cos(tipAngle), y: center.y + gaugeRadius * sin(tipAngle))
    let tipRadius = gaugeStrokeWidth * (isMicro ? 0.55 : 0.62)
    ctx.saveGState()
    if !isMicro {
        ctx.setShadow(
            offset: .zero,
            blur: 20,
            color: srgbColor(244, 63, 94, 0.85, in: colorSpace)
        )
    }
    ctx.setFillColor(srgbColor(255, 255, 255, 0.96, in: colorSpace))
    ctx.fillEllipse(
        in: CGRect(
            x: tipPoint.x - tipRadius,
            y: tipPoint.y - tipRadius,
            width: tipRadius * 2,
            height: tipRadius * 2
        )
    )
    ctx.restoreGState()

    // 5. Centered Minimalist Chip + Thermometer / Pulse Core Glyph
    drawCenterCoreGlyph(ctx: ctx, center: center, isMicro: isMicro, isSmall: isSmall, colorSpace: colorSpace)

    // Bottom subtle status indicator pill inside the gauge opening (at >= 64px)
    if !isMicro {
        let pillW: CGFloat = 116
        let pillH: CGFloat = 20
        let pillRect = CGRect(x: center.x - pillW * 0.5, y: center.y - gaugeRadius + 12, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setFillColor(srgbColor(34, 211, 238, 0.22, in: colorSpace))
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(srgbColor(34, 211, 238, 0.45, in: colorSpace))
        ctx.setLineWidth(3.0)
        ctx.strokePath()
        ctx.restoreGState()
    }

    return ctx.makeImage()
}

private func drawCenterCoreGlyph(
    ctx: CGContext,
    center: CGPoint,
    isMicro: Bool,
    isSmall: Bool,
    colorSpace: CGColorSpace
) {
    if isMicro {
        // At 16px/32px, render a bold, high-contrast thermometer silhouette without thin subpixel borders
        let stemWidth: CGFloat = 72.0
        let stemHeight: CGFloat = 176.0
        let bulbRadius: CGFloat = 72.0
        let bulbCenter = CGPoint(x: center.x, y: center.y - 68.0)
        let stemRect = CGRect(
            x: center.x - stemWidth * 0.5,
            y: bulbCenter.y + 12.0,
            width: stemWidth,
            height: stemHeight
        )

        ctx.saveGState()
        ctx.setFillColor(srgbColor(248, 250, 252, 1.0, in: colorSpace))
        ctx.addPath(
            CGPath(
                roundedRect: stemRect,
                cornerWidth: stemWidth * 0.5,
                cornerHeight: stemWidth * 0.5,
                transform: nil
            )
        )
        ctx.fillPath()
        ctx.fillEllipse(
            in: CGRect(
                x: bulbCenter.x - bulbRadius,
                y: bulbCenter.y - bulbRadius,
                width: bulbRadius * 2,
                height: bulbRadius * 2
            )
        )
        ctx.restoreGState()

        let fillStemW: CGFloat = 34.0
        let fillStemH: CGFloat = 126.0
        let fillBulbR: CGFloat = 40.0
        let fillStemRect = CGRect(
            x: center.x - fillStemW * 0.5,
            y: bulbCenter.y,
            width: fillStemW,
            height: fillStemH
        )

        ctx.saveGState()
        let fillPath = CGMutablePath()
        fillPath.addRoundedRect(in: fillStemRect, cornerWidth: fillStemW * 0.5, cornerHeight: fillStemW * 0.5)
        fillPath.addEllipse(
            in: CGRect(
                x: bulbCenter.x - fillBulbR,
                y: bulbCenter.y - fillBulbR,
                width: fillBulbR * 2,
                height: fillBulbR * 2
            )
        )
        ctx.addPath(fillPath)
        ctx.clip()
        if let mercuryGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                srgbColor(245, 158, 11, 1.0, in: colorSpace),
                srgbColor(244, 63, 94, 1.0, in: colorSpace),
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                mercuryGrad,
                start: CGPoint(x: center.x, y: fillStemRect.maxY),
                end: CGPoint(x: center.x, y: bulbCenter.y - fillBulbR),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()
        return
    }

    // Chip core housing (subtle rounded square behind the thermometer glyph)
    let chipSize: CGFloat = 236.0
    let chipRect = CGRect(
        x: center.x - chipSize * 0.5,
        y: center.y - chipSize * 0.5,
        width: chipSize,
        height: chipSize
    )
    let chipPath = makeContinuousSquirclePath(in: chipRect, cornerRadius: chipSize * 0.26)

    // Chip pins
    let pinCount = 3
    let pinSpacing: CGFloat = 56.0
    let pinLength: CGFloat = 28.0
    let pinWidth: CGFloat = isSmall ? 18.0 : 14.0
    let pinColor = srgbColor(125, 211, 252, 0.45, in: colorSpace)
    ctx.saveGState()
    ctx.setFillColor(pinColor)
    for i in 0..<pinCount {
        let offset = CGFloat(i - 1) * pinSpacing
        ctx.fill(
            CGRect(x: center.x + offset - pinWidth * 0.5, y: chipRect.maxY - 2, width: pinWidth, height: pinLength)
        )
        ctx.fill(
            CGRect(
                x: center.x + offset - pinWidth * 0.5,
                y: chipRect.minY - pinLength + 2,
                width: pinWidth,
                height: pinLength
            )
        )
        ctx.fill(
            CGRect(
                x: chipRect.minX - pinLength + 2,
                y: center.y + offset - pinWidth * 0.5,
                width: pinLength,
                height: pinWidth
            )
        )
        ctx.fill(
            CGRect(x: chipRect.maxX - 2, y: center.y + offset - pinWidth * 0.5, width: pinLength, height: pinWidth)
        )
    }
    ctx.restoreGState()

    // Chip body gradient fill + crisp border
    ctx.saveGState()
    ctx.addPath(chipPath)
    ctx.clip()
    if let chipGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            srgbColor(32, 50, 82, 1.0, in: colorSpace),
            srgbColor(16, 27, 48, 1.0, in: colorSpace),
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            chipGrad,
            start: CGPoint(x: center.x, y: chipRect.maxY),
            end: CGPoint(x: center.x, y: chipRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(chipPath)
    ctx.setStrokeColor(srgbColor(148, 210, 255, 0.36, in: colorSpace))
    ctx.setLineWidth(8.0)
    ctx.strokePath()
    ctx.restoreGState()

    // Bold minimalist thermometer silhouette centered inside the chip
    let stemWidth: CGFloat = 38.0
    let stemHeight: CGFloat = 114.0
    let bulbRadius: CGFloat = 40.0
    let bulbCenter = CGPoint(x: center.x, y: center.y - 44.0)
    let stemRect = CGRect(
        x: center.x - stemWidth * 0.5,
        y: bulbCenter.y + 8.0,
        width: stemWidth,
        height: stemHeight
    )

    // Outer white thermometer shell
    ctx.saveGState()
    ctx.setFillColor(srgbColor(241, 245, 249, 0.96, in: colorSpace))
    let stemPath = CGPath(
        roundedRect: stemRect,
        cornerWidth: stemWidth * 0.5,
        cornerHeight: stemWidth * 0.5,
        transform: nil
    )
    ctx.addPath(stemPath)
    ctx.fillPath()
    ctx.fillEllipse(
        in: CGRect(
            x: bulbCenter.x - bulbRadius,
            y: bulbCenter.y - bulbRadius,
            width: bulbRadius * 2,
            height: bulbRadius * 2
        )
    )
    ctx.restoreGState()

    // Inner dark cavity for crisp contrast
    let cavityInset: CGFloat = 9.0
    let cavityStemRect = stemRect.insetBy(dx: cavityInset, dy: cavityInset)
    let cavityBulbRadius = bulbRadius - cavityInset
    ctx.saveGState()
    ctx.setFillColor(srgbColor(15, 23, 42, 1.0, in: colorSpace))
    let cavityStemPath = CGPath(
        roundedRect: cavityStemRect,
        cornerWidth: cavityStemRect.width * 0.5,
        cornerHeight: cavityStemRect.width * 0.5,
        transform: nil
    )
    ctx.addPath(cavityStemPath)
    ctx.fillPath()
    ctx.fillEllipse(
        in: CGRect(
            x: bulbCenter.x - cavityBulbRadius,
            y: bulbCenter.y - cavityBulbRadius,
            width: cavityBulbRadius * 2,
            height: cavityBulbRadius * 2
        )
    )
    ctx.restoreGState()

    // Mercury/thermal fill inside cavity (amber-coral glow)
    let fillInset: CGFloat = 4.0
    let fillBulbR = cavityBulbRadius - fillInset
    let fillStemW = cavityStemRect.width - fillInset * 2
    let fillStemH = cavityStemRect.height * 0.68
    let fillStemRect = CGRect(
        x: center.x - fillStemW * 0.5,
        y: bulbCenter.y,
        width: fillStemW,
        height: fillStemH
    )

    ctx.saveGState()
    let fillPath = CGMutablePath()
    fillPath.addRoundedRect(in: fillStemRect, cornerWidth: fillStemW * 0.5, cornerHeight: fillStemW * 0.5)
    fillPath.addEllipse(
        in: CGRect(
            x: bulbCenter.x - fillBulbR,
            y: bulbCenter.y - fillBulbR,
            width: fillBulbR * 2,
            height: fillBulbR * 2
        )
    )
    ctx.addPath(fillPath)
    ctx.clip()

    if let mercuryGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            srgbColor(245, 158, 11, 1.0, in: colorSpace),
            srgbColor(244, 63, 94, 1.0, in: colorSpace),
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            mercuryGrad,
            start: CGPoint(x: center.x, y: fillStemRect.maxY),
            end: CGPoint(x: center.x, y: bulbCenter.y - fillBulbR),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()
}

// MARK: - PNG Writer

private func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(
            domain: "GenerateIcon",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Failed to create CGImageDestination for \(url.path)"]
        )
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(
            domain: "GenerateIcon",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG at \(url.path)"]
        )
    }
}

// MARK: - ICNS Container Assembly

private func appendBigEndianUInt32(_ value: UInt32, to data: inout Data) {
    var big = value.bigEndian
    withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
}

private func writeICNS(from iconsetURL: URL, to icnsURL: URL) throws {
    var body = Data()
    for slot in iconSlots {
        let pngURL = iconsetURL.appendingPathComponent(slot.filename)
        let pngData = try Data(contentsOf: pngURL)
        guard let typeBytes = slot.icnsOSType.data(using: .ascii), typeBytes.count == 4 else {
            throw NSError(
                domain: "GenerateIcon",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Invalid OSType '\(slot.icnsOSType)'"]
            )
        }
        body.append(typeBytes)
        appendBigEndianUInt32(UInt32(8 + pngData.count), to: &body)
        body.append(pngData)
    }

    var container = Data("icns".utf8)
    appendBigEndianUInt32(UInt32(8 + body.count), to: &container)
    container.append(body)

    try FileManager.default.createDirectory(
        at: icnsURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try container.write(to: icnsURL, options: .atomic)
}

// MARK: - Main Entrypoint

private func main() throws {
    var outputPath = "./build/AppIcon.iconset"
    var icnsPath: String?

    let args = Array(CommandLine.arguments.dropFirst())
    var index = 0
    while index < args.count {
        let arg = args[index]
        if arg == "--icns" {
            guard index + 1 < args.count else {
                throw NSError(
                    domain: "GenerateIcon",
                    code: 5,
                    userInfo: [NSLocalizedDescriptionKey: "--icns requires an output file path"]
                )
            }
            icnsPath = args[index + 1]
            index += 2
        } else if !arg.hasPrefix("-") {
            outputPath = arg
            index += 1
        } else {
            throw NSError(
                domain: "GenerateIcon",
                code: 6,
                userInfo: [NSLocalizedDescriptionKey: "Unknown argument: \(arg)"]
            )
        }
    }

    let outputURL = URL(fileURLWithPath: outputPath, isDirectory: true)
    try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

    for slot in iconSlots {
        guard let cgImage = renderIcon(pixelSize: slot.pixelSize) else {
            throw NSError(
                domain: "GenerateIcon",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Failed to render \(slot.filename) (\(slot.pixelSize)px)"]
            )
        }
        let fileURL = outputURL.appendingPathComponent(slot.filename)
        try writePNG(cgImage, to: fileURL)
    }

    print("Generated \(iconSlots.count) iconset PNGs in \(outputURL.path)")

    if let icnsPath {
        let icnsURL = URL(fileURLWithPath: icnsPath)
        try writeICNS(from: outputURL, to: icnsURL)
        print("Assembled ICNS container at \(icnsURL.path)")
    }
}

do {
    try main()
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
