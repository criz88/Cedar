#!/usr/bin/env swift
// Generates the Icon Composer document (App/Resources/AppIcon.icon) for Cedar / Canopy
// and refreshes the legacy fallback App/Resources/AppIcon.icns via Icon Composer's ictool.
// Xcode compiles App/Resources/AppIcon.icon directly into Assets.car (macOS Liquid Glass
// Default / Dark / Clear / Tinted) + AppIcon.icns during build.
// Usage: swift scripts/make-app-icon.swift [--export-previews <dir>]
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconBundle = root.appendingPathComponent("App/Resources/AppIcon.icon")
let assetsDir = iconBundle.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

let scale = 1.13
let yOffset = -4.0

func mapPt(_ x: Double, _ y: Double) -> (Double, Double) {
    (512.0 + (x - 512.0) * scale, 512.0 + (y - 512.0) * scale + yOffset)
}

func fmt(_ v: Double) -> String { String(format: "%.2f", v) }

func roundedTrianglePath(
    apex: (Double, Double),
    bl: (Double, Double),
    br: (Double, Double),
    rTop: Double,
    rSide: Double
) -> String {
    let pts = [mapPt(apex.0, apex.1), mapPt(br.0, br.1), mapPt(bl.0, bl.1)]
    let radii = [rTop * scale, rSide * scale, rSide * scale]
    var segs: [((Double, Double), (Double, Double), Double)] = []
    for i in 0..<3 {
        let pPrev = pts[(i + 2) % 3]
        let pCurr = pts[i]
        let pNext = pts[(i + 1) % 3]
        let r = radii[i]
        let v1 = (pPrev.0 - pCurr.0, pPrev.1 - pCurr.1)
        let v2 = (pNext.0 - pCurr.0, pNext.1 - pCurr.1)
        let l1 = hypot(v1.0, v1.1)
        let l2 = hypot(v2.0, v2.1)
        let u1 = (v1.0 / l1, v1.1 / l1)
        let u2 = (v2.0 / l2, v2.1 / l2)
        let dot = max(-1.0, min(1.0, u1.0 * u2.0 + u1.1 * u2.1))
        let angle = acos(dot)
        let d = r / tan(angle / 2.0)
        let t1 = (pCurr.0 + u1.0 * d, pCurr.1 + u1.1 * d)
        let t2 = (pCurr.0 + u2.0 * d, pCurr.1 + u2.1 * d)
        segs.append((t1, t2, r))
    }
    var parts = ["M \(fmt(segs[0].0.0)) \(fmt(segs[0].0.1))"]
    for i in 0..<3 {
        let (_, t2, r) = segs[i]
        let nextT1 = segs[(i + 1) % 3].0
        parts.append("A \(fmt(r)) \(fmt(r)) 0 0 1 \(fmt(t2.0)) \(fmt(t2.1))")
        parts.append("L \(fmt(nextT1.0)) \(fmt(nextT1.1))")
    }
    parts.append("Z")
    return parts.joined(separator: " ")
}

// 1. Upper Canopy
let upperD = roundedTrianglePath(apex: (512, 184), bl: (262, 474), br: (762, 474), rTop: 34, rSide: 36)
let uTop = mapPt(512, 200).1
let uBot = mapPt(512, 474).1
let upperSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="g-upper" x1="512" y1="\(String(format: "%.1f", uTop))" x2="512" y2="\(String(format: "%.1f", uBot))" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#B6FFE5"/>
      <stop offset="48%" stop-color="#62DBB2"/>
      <stop offset="100%" stop-color="#399C83"/>
    </linearGradient>
  </defs>
  <path d="\(upperD)" fill="url(#g-upper)"/>
</svg>
"""
try upperSVG.write(to: assetsDir.appendingPathComponent("canopy-upper.svg"), atomically: true, encoding: .utf8)

// 2. Lower Canopy
let lowerD = roundedTrianglePath(apex: (512, 290), bl: (196, 668), br: (828, 668), rTop: 36, rSide: 40)
let lTop = mapPt(512, 308).1
let lBot = mapPt(512, 668).1
let lowerSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="g-lower" x1="512" y1="\(String(format: "%.1f", lTop))" x2="512" y2="\(String(format: "%.1f", lBot))" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#76E9C5"/>
      <stop offset="46%" stop-color="#3A9688"/>
      <stop offset="100%" stop-color="#226266"/>
    </linearGradient>
  </defs>
  <path d="\(lowerD)" fill="url(#g-lower)"/>
</svg>
"""
try lowerSVG.write(to: assetsDir.appendingPathComponent("canopy-lower.svg"), atomically: true, encoding: .utf8)

// 3. Right Base Pill
let (rx1, ry1) = mapPt(438, 754)
let (rx2, ry2) = mapPt(652, 806)
let rh = ry2 - ry1
let rr = rh / 2.0
let rMidY = (ry1 + ry2) / 2.0
let baseRightSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="g-base-r" x1="\(String(format: "%.1f", rx1))" y1="\(String(format: "%.1f", rMidY))" x2="\(String(format: "%.1f", rx2))" y2="\(String(format: "%.1f", rMidY))" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#2D786C"/>
      <stop offset="38%" stop-color="#3B9281"/>
      <stop offset="68%" stop-color="#62CCAF"/>
      <stop offset="100%" stop-color="#7EE4C8"/>
    </linearGradient>
  </defs>
  <rect x="\(fmt(rx1))" y="\(fmt(ry1))" width="\(fmt(rx2 - rx1))" height="\(fmt(rh))" rx="\(fmt(rr))" ry="\(fmt(rr))" fill="url(#g-base-r)"/>
</svg>
"""
try baseRightSVG.write(to: assetsDir.appendingPathComponent("base-right.svg"), atomically: true, encoding: .utf8)

// 4. Left L-Curved Stem
let (sxL, syTop) = mapPt(486, 474)
let (sxR, _) = mapPt(538, 474)
let sw = sxR - sxL
let srCap = sw / 2.0
let srIn = 26.0 * scale
let srOut = srIn + sw
let syBotTop = mapPt(512, 754).1
let syBotBot = mapPt(512, 806).1
let sxBend = sxL - srIn
let syBend = syBotTop - srIn
let sxLeftCap = mapPt(398, 780).0

let stemD = [
    "M \(fmt(sxL)) \(fmt(syTop))",
    "L \(fmt(sxR)) \(fmt(syTop))",
    "L \(fmt(sxR)) \(fmt(syBend))",
    "A \(fmt(srOut)) \(fmt(srOut)) 0 0 1 \(fmt(sxBend)) \(fmt(syBotBot))",
    "L \(fmt(sxLeftCap)) \(fmt(syBotBot))",
    "A \(fmt(srCap)) \(fmt(srCap)) 0 0 1 \(fmt(sxLeftCap)) \(fmt(syBotTop))",
    "L \(fmt(sxBend)) \(fmt(syBotTop))",
    "A \(fmt(srIn)) \(fmt(srIn)) 0 0 0 \(fmt(sxL)) \(fmt(syBend))",
    "Z",
].joined(separator: " ")

let stemSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="g-stem" x1="512" y1="\(String(format: "%.1f", syTop))" x2="\(String(format: "%.1f", sxLeftCap))" y2="\(String(format: "%.1f", syBotBot))" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#3E9E87"/>
      <stop offset="50%" stop-color="#6DD8BB"/>
      <stop offset="82%" stop-color="#8AF0D2"/>
      <stop offset="100%" stop-color="#5FC2A8"/>
    </linearGradient>
  </defs>
  <path d="\(stemD)" fill="url(#g-stem)"/>
</svg>
"""
try stemSVG.write(to: assetsDir.appendingPathComponent("stem-left.svg"), atomically: true, encoding: .utf8)

let iconJSON = """
{
  "fill" : {
    "linear-gradient" : [
      "extended-srgb:0.15686,0.16078,0.16471,1.00000",
      "extended-srgb:0.06275,0.06667,0.07059,1.00000"
    ]
  },
  "groups" : [
    {
      "blur-material" : 0.04,
      "layers" : [
        {
          "glass" : true,
          "image-name" : "canopy-upper.svg",
          "name" : "Upper Canopy"
        }
      ],
      "lighting" : "individual",
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.45
      },
      "specular" : true,
      "translucency" : {
        "enabled" : true,
        "value" : 0.36
      }
    },
    {
      "blur-material" : 0.04,
      "layers" : [
        {
          "glass" : true,
          "image-name" : "canopy-lower.svg",
          "name" : "Lower Canopy"
        }
      ],
      "lighting" : "individual",
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.5
      },
      "specular" : true,
      "translucency" : {
        "enabled" : true,
        "value" : 0.52
      }
    },
    {
      "layers" : [
        {
          "glass" : true,
          "image-name" : "stem-left.svg",
          "name" : "Stem"
        }
      ],
      "lighting" : "individual",
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.48
      },
      "specular" : true,
      "translucency" : {
        "enabled" : false,
        "value" : 0
      }
    },
    {
      "layers" : [
        {
          "glass" : true,
          "image-name" : "base-right.svg",
          "name" : "Base Right"
        }
      ],
      "lighting" : "individual",
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.4
      },
      "specular" : true,
      "translucency" : {
        "enabled" : false,
        "value" : 0
      }
    }
  ],
  "supported-platforms" : {
    "squares" : [
      "macOS"
    ]
  }
}
"""
try iconJSON.write(to: iconBundle.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
print("wrote", iconBundle.path)

func run(_ launchPath: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launchPath)
    p.arguments = args
    try! p.run()
    p.waitUntilExit()
    if p.terminationStatus != 0 {
        fputs("command failed (\(p.terminationStatus)): \(launchPath) \(args.joined(separator: " "))\n", stderr)
        exit(p.terminationStatus)
    }
}

// Refresh App/Resources/AppIcon.icns from AppIcon.icon via Xcode's official actool.
let tmpOut = FileManager.default.temporaryDirectory.appendingPathComponent("cedar-actool-\(ProcessInfo.processInfo.processIdentifier)")
try? FileManager.default.removeItem(at: tmpOut)
try FileManager.default.createDirectory(at: tmpOut, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmpOut) }

run("/usr/bin/xcrun", [
    "actool", iconBundle.path,
    "--compile", tmpOut.path,
    "--output-format", "human-readable-text",
    "--output-partial-info-plist", tmpOut.appendingPathComponent("partial.plist").path,
    "--app-icon", "AppIcon",
    "--include-all-app-icons",
    "--enable-on-demand-resources", "NO",
    "--development-region", "en",
    "--target-device", "mac",
    "--minimum-deployment-target", "14.0",
    "--platform", "macosx",
])

let icnsDest = root.appendingPathComponent("App/Resources/AppIcon.icns")
try? FileManager.default.removeItem(at: icnsDest)
try FileManager.default.copyItem(at: tmpOut.appendingPathComponent("AppIcon.icns"), to: icnsDest)
print("wrote", icnsDest.path)

if let idx = CommandLine.arguments.firstIndex(of: "--export-previews"), idx + 1 < CommandLine.arguments.count {
    let previewDir = URL(fileURLWithPath: CommandLine.arguments[idx + 1])
    try FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)
    let ictool = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
    for rendition in ["Default", "Dark", "ClearLight", "ClearDark", "TintedDark"] {
        var args = [
            iconBundle.path,
            "--export-image",
            "--output-file", previewDir.appendingPathComponent("Cedar-\(rendition).png").path,
            "--platform", "macOS",
            "--rendition", rendition,
            "--width", "1024",
            "--height", "1024",
            "--scale", "1",
        ]
        if rendition.hasPrefix("Tinted") {
            args += ["--tint-color", "0.45", "--tint-strength", "0.75"]
        }
        run(ictool, args)
    }
    print("exported previews to", previewDir.path)
}
