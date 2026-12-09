// Placeholder app icon from a stable-preview screenshot (2026-12-09).
//
//   swiftc -O app/scripts/make_icon.swift -o /tmp/make_icon
//   /tmp/make_icon SHOT.png MASK.png OUT.png panelX panelY headX headY headSize
//
// SHOT: a full-size game screenshot; MASK: the importer's silhouette mask
// (751x462, white = horse) of a clean shot with the horse in the same place;
// panelX/Y: the preview panel's position in SHOT (screenshots table `panel`);
// headX/Y/Size: the head square inside the panel. Writes a 1024x1024 PNG with
// a transparent background. Then: `cd app/src-tauri && cargo tauri icon
// ../../docs/icon.png` (delete icons/android and icons/ios) and
// app/scripts/package.sh.
//
// docs/icon.png (197) was made from Gorgon-2026-12-04-17-17-37Z.png (black
// background, full size) with the mask of the beige shot three minutes later
// (horse_images/2026-12-04/baby_horse_197_172007_mask.png):
//   1710 298 235 82 220
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let a = CommandLine.arguments
func load(_ p: String) -> CGImage {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}
let shot = load(a[1]), mask = load(a[2])
let (px, py, hx, hy, hs) = (Int(a[4])!, Int(a[5])!, Int(a[6])!, Int(a[7])!, Int(a[8])!)

// The head square, in screenshot pixels, and the same square of the mask.
let head = shot.cropping(to: CGRect(x: px + hx, y: py + hy, width: hs, height: hs))!
let headMask = mask.cropping(to: CGRect(x: hx, y: hy, width: hs, height: hs))!

// Mask as 8-bit grey (white = horse) for CGImage masking.
let grey = CGColorSpaceCreateDeviceGray()
let mctx = CGContext(data: nil, width: hs, height: hs, bitsPerComponent: 8, bytesPerRow: hs,
                     space: grey, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
mctx.draw(headMask, in: CGRect(x: 0, y: 0, width: hs, height: hs))
// Drop the legs and chest beside the muzzle with a slanted "neck" cut
// (CG origin is bottom-left).
let f = Double(hs)
mctx.setFillColor(gray: 0, alpha: 1)
mctx.beginPath()
mctx.move(to: CGPoint(x: 0.47 * f, y: 0))
mctx.addLine(to: CGPoint(x: f, y: 0))
mctx.addLine(to: CGPoint(x: f, y: 0.42 * f))
mctx.closePath()
mctx.fillPath()

// Fill holes: background pixels not reachable from the border become horse.
let buf = mctx.data!.bindMemory(to: UInt8.self, capacity: hs * hs)
var seen = [Bool](repeating: false, count: hs * hs)
var stack: [Int] = []
for i in 0..<hs { for j in [i, (hs - 1) * hs + i, i * hs, i * hs + hs - 1] where buf[j] < 128 && !seen[j] { seen[j] = true; stack.append(j) } }
while let j = stack.popLast() {
    let (x, y) = (j % hs, j / hs)
    for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < hs && ny < hs {
        let k = ny * hs + nx
        if !seen[k] && buf[k] < 128 { seen[k] = true; stack.append(k) }
    }
}
for j in 0..<(hs * hs) where buf[j] < 128 && !seen[j] { buf[j] = 255 }
let alpha = mctx.makeImage()!

// Draw the head clipped to the mask on a transparent 1024 canvas.
let size = 1024
let rgb = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                    space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
ctx.interpolationQuality = .high
// A small margin so the head does not touch the edges.
let r = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: 48, dy: 48)
ctx.clip(to: r, mask: alpha)
ctx.draw(head, in: r)
let out = ctx.makeImage()!

let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3]) as CFURL,
                                           UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, out, nil)
CGImageDestinationFinalize(dest)
print("wrote \(a[3])")
