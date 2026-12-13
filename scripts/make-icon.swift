#!/usr/bin/env swift
// Renders template menu-bar icons matching macOS's 22×16pt input-source badge proportions, with a
// right-edge notch to distinguish Cedar (青杉) from the built-in system input methods.
// Solid = Simplified (简体), outlined = Traditional (繁體 / 粵語).
// Usage:
//   swift scripts/make-icon.swift                    # regenerate all 7 icons in App/Resources
//   swift scripts/make-icon.swift <glyph> <file> [--outline]
import AppKit

struct IconSpec {
    let glyph: String
    let file: String
    let outline: Bool
    let traditional: Bool
}

let allIcons: [IconSpec] = [
    IconSpec(glyph: "拼", file: "MenuIcon.pdf", outline: false, traditional: false),
    IconSpec(glyph: "双", file: "MenuIconShuangpin.pdf", outline: false, traditional: false),
    IconSpec(glyph: "五", file: "MenuIconWubi.pdf", outline: false, traditional: false),
    IconSpec(glyph: "拼", file: "MenuIconHant.pdf", outline: true, traditional: true),
    IconSpec(glyph: "雙", file: "MenuIconShuangpinHant.pdf", outline: true, traditional: true),
    IconSpec(glyph: "注", file: "MenuIconZhuyin.pdf", outline: true, traditional: true),
    IconSpec(glyph: "粵", file: "MenuIconJyutping.pdf", outline: true, traditional: true),
]

/// Rounded 22×16 capsule with a crisp V-notch centred on the right edge.
func notchedBadgePath(in rect: CGRect, notchDepth: CGFloat, notchHalfHeight: CGFloat) -> CGPath {
    let minX = rect.minX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let midY = rect.midY
    let rLeft: CGFloat = min(4.6, rect.height * 0.29)
    let rRight: CGFloat = min(3.6, rect.height * 0.23)
    let tipX = maxX - notchDepth
    let topNotchY = midY + notchHalfHeight
    let botNotchY = midY - notchHalfHeight

    let p = CGMutablePath()
    // Start at bottom-middle, walk counter-clockwise (bottom -> right notch -> top -> left)
    p.move(to: CGPoint(x: rect.midX, y: minY))
    // Bottom-right corner up into lower notch edge
    p.addArc(tangent1End: CGPoint(x: maxX, y: minY),
             tangent2End: CGPoint(x: maxX, y: botNotchY),
             radius: rRight)
    // Lower shoulder into notch apex
    p.addArc(tangent1End: CGPoint(x: maxX, y: botNotchY),
             tangent2End: CGPoint(x: tipX, y: midY),
             radius: 1.0)
    // Notch apex
    p.addArc(tangent1End: CGPoint(x: tipX, y: midY),
             tangent2End: CGPoint(x: maxX, y: topNotchY),
             radius: 0.7)
    // Upper shoulder to top-right corner
    p.addArc(tangent1End: CGPoint(x: maxX, y: topNotchY),
             tangent2End: CGPoint(x: maxX, y: maxY),
             radius: 1.0)
    p.addArc(tangent1End: CGPoint(x: maxX, y: maxY),
             tangent2End: CGPoint(x: minX, y: maxY),
             radius: rRight)
    // Top-left & bottom-left native pill corners
    p.addArc(tangent1End: CGPoint(x: minX, y: maxY),
             tangent2End: CGPoint(x: minX, y: minY),
             radius: rLeft)
    p.addArc(tangent1End: CGPoint(x: minX, y: minY),
             tangent2End: CGPoint(x: rect.midX, y: minY),
             radius: rLeft)
    p.closeSubpath()
    return p
}

func glyphPath(for glyph: String, size: CGFloat, traditional: Bool) -> CGPath {
    // Request PingFang SC/TC Semibold explicitly; SF Pro's CJK fallback drops to Regular in CoreText.
    let name = traditional ? "PingFangTC-Semibold" : "PingFangSC-Semibold"
    let font = NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: .semibold)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: [.font: font]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for (g, p) in zip(glyphs, positions) {
            if let gPath = CTFontCreatePathForGlyph(runFont, g, nil) {
                path.addPath(gPath, transform: CGAffineTransform(translationX: p.x, y: p.y))
            }
        }
    }
    return path
}

func render(_ spec: IconSpec, to directory: URL) throws {
    let size = NSSize(width: 22, height: 16)
    var box = CGRect(origin: .zero, size: size)
    let data = NSMutableData()
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    let ctx = CGContext(consumer: consumer, mediaBox: &box, nil)!
    ctx.beginPDFPage(nil)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    // Keep outer silhouette consistent across solid and outlined variants (22×16pt).
    let notchDepth: CGFloat = 2.9
    let opticalShiftX: CGFloat = -1.1

    if spec.outline {
        let lineWidth: CGFloat = 1.4
        let strokeRect = box.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        let border = notchedBadgePath(in: strokeRect, notchDepth: notchDepth - 0.15, notchHalfHeight: 3.35)
        ctx.addPath(border)
        ctx.setStrokeColor(.black)
        ctx.setLineWidth(lineWidth)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()

        let gp = glyphPath(for: spec.glyph, size: 9.8, traditional: spec.traditional)
        let gb = gp.boundingBoxOfPath
        let centered = CGMutablePath()
        centered.addPath(gp, transform: CGAffineTransform(
            translationX: box.midX + opticalShiftX - gb.midX,
            y: box.midY - gb.midY
        ))
        ctx.addPath(centered)
        ctx.setFillColor(.black)
        ctx.fillPath()
    } else {
        // PDF has no knockout blending, so cut the glyph out with an even-odd fill.
        let gp = glyphPath(for: spec.glyph, size: 10.8, traditional: spec.traditional)
        let gb = gp.boundingBoxOfPath
        let shape = CGMutablePath()
        shape.addPath(notchedBadgePath(in: box, notchDepth: notchDepth, notchHalfHeight: 3.6))
        shape.addPath(gp, transform: CGAffineTransform(
            translationX: box.midX + opticalShiftX - gb.midX,
            y: box.midY - gb.midY
        ))
        ctx.addPath(shape)
        ctx.setFillColor(.black)
        ctx.fillPath(using: .evenOdd)
    }

    NSGraphicsContext.current = nil
    ctx.endPDFPage()
    ctx.closePDF()
    let out = directory.appendingPathComponent(spec.file)
    try (data as Data).write(to: out)
    print("wrote", out.path)
}

let resourcesDir = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("App/Resources")

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty {
    for spec in allIcons {
        try render(spec, to: resourcesDir)
    }
} else {
    let glyph = args[0]
    let file = args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "MenuIcon.pdf"
    let outline = args.contains("--outline")
    try render(IconSpec(glyph: glyph, file: file, outline: outline, traditional: outline), to: resourcesDir)
}
