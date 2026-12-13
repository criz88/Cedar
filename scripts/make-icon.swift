#!/usr/bin/env swift
// Renders a template menu-bar icon: a rounded square with the glyph knocked out, in the style of
// the system's Chinese input source icons.
// Usage: swift scripts/make-icon.swift [glyph] [file]   (defaults: 原 MenuIcon.pdf; 繁 MenuIconHant.pdf)
import AppKit

let glyph = CommandLine.arguments.dropFirst().first ?? "原"
let size = NSSize(width: 16, height: 16)
let file = CommandLine.arguments.dropFirst(2).first ?? "MenuIcon.pdf"
let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("App/Resources/\(file)")

var box = CGRect(origin: .zero, size: size)
let data = NSMutableData()
let consumer = CGDataConsumer(data: data as CFMutableData)!
let ctx = CGContext(consumer: consumer, mediaBox: &box, nil)!
ctx.beginPDFPage(nil)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

let rect = box.insetBy(dx: 0.5, dy: 1)
// PDF has no knockout blending, so cut the glyph out with an even-odd fill.
let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: [.font: font]))
let glyphPath = CGMutablePath()
for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
    let count = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: count)
    var positions = [CGPoint](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(), &glyphs)
    CTRunGetPositions(run, CFRange(), &positions)
    for (g, p) in zip(glyphs, positions) {
        if let path = CTFontCreatePathForGlyph(runFont, g, nil) {
            glyphPath.addPath(path, transform: CGAffineTransform(translationX: p.x, y: p.y))
        }
    }
}
let bounds = glyphPath.boundingBoxOfPath
let shape = CGMutablePath()
shape.addPath(CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil))
shape.addPath(glyphPath, transform: CGAffineTransform(translationX: rect.midX - bounds.midX, y: rect.midY - bounds.midY))
ctx.addPath(shape)
ctx.setFillColor(.black)
ctx.fillPath(using: .evenOdd)

NSGraphicsContext.current = nil
ctx.endPDFPage()
ctx.closePDF()
try! (data as Data).write(to: out)
print("wrote", out.path)
