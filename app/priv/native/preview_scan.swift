// preview_scan: reads a Project: Gorgon screenshot of the stable preview.
//
//   preview_scan analyze <screenshot.png> <crop.jpg> <mask.png> [full]
//       Prints JSON: the preview panel (if any), its background, the horse
//       silhouette's measurements and confidence numbers, and all text found
//       below the panel (name, breed, parents, stats) with positions.
//       Writes a half-size JPEG crop of panel + info (full size with `full`)
//       and the silhouette mask (PNG).
//       Without a panel, infoText is the text of the whole image and no
//       files are written.
//   preview_scan ocr <screenshot.png> x,y,w,h [x,y,w,h ...]
//       Prints a JSON array (one entry per box) of the text read in each box,
//       enlarged 4x first: a second chance for short values the full pass missed.
//   preview_scan trash <file>
//       Moves the file to the user's Trash (recoverable).
//
// Uses only macOS frameworks (ImageIO, CoreGraphics, Vision). Elixir decides
// what the numbers mean (Gorgon.Importer.Screenshots).

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

struct Rect: Codable { let x: Int; let y: Int; let w: Int; let h: Int }
struct TextLine: Codable { let text: String; let x: Int; let y: Int; let w: Int; let h: Int }

struct Silhouette: Codable {
  let top: Int; let bottom: Int; let left: Int; let right: Int
  let width: Int; let height: Int; let area: Int
  let strayPixels: Int      // foreground outside the largest connected shape
  let weakEdgeFraction: Double  // share of non-background pixels barely off background
}

struct Result: Codable {
  let imageWidth: Int; let imageHeight: Int
  let panel: Rect?
  let background: [Int]?
  let silhouette: Silhouette?
  let panelText: [TextLine]
  let infoText: [TextLine]
}

func fail(_ msg: String) -> Never {
  FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
  exit(1)
}

func load(_ path: String) -> CGImage {
  guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
  else { fail("cannot read image \(path)") }
  return img
}

// RGBA bytes, row 0 = top of the image. Drawn in the image's own colour
// space so pixel values are not colour-converted.
func pixels(_ img: CGImage) -> [UInt8] {
  let w = img.width, h = img.height
  var data = [UInt8](repeating: 0, count: w * h * 4)
  let space = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
  data.withUnsafeMutableBytes { buf in
    let ctx = CGContext(
      data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
  }
  return data
}

// The two preview backgrounds (beige, black), as seen in Nick's screenshots.
let backgrounds: [[Int]] = [[178, 156, 134], [0, 0, 0]]

func diff(_ p: [UInt8], _ i: Int, _ c: [Int]) -> Int {
  abs(Int(p[i]) - c[0]) + abs(Int(p[i + 1]) - c[1]) + abs(Int(p[i + 2]) - c[2])
}

// Largest axis-aligned block of one background colour: rows with many
// matching pixels form bands; within a band, columns that match in at least
// a twentieth of the band's rows form the panel (the horse covers the rest).
func findPanel(_ p: [UInt8], _ w: Int, _ h: Int) -> (Rect, [Int])? {
  var best: (Rect, [Int], Int)? = nil
  for bg in backgrounds {
    var rowCount = [Int](repeating: 0, count: h)
    for y in 0..<h {
      var n = 0
      for x in 0..<w where diff(p, (y * w + x) * 4, bg) <= 12 { n += 1 }
      rowCount[y] = n
    }
    var y = 0
    while y < h {
      guard rowCount[y] >= w * 8 / 100 else { y += 1; continue }
      let y0 = y
      while y < h && rowCount[y] >= w * 8 / 100 { y += 1 }
      let y1 = y  // exclusive
      let bandH = y1 - y0
      if bandH < h * 8 / 100 { continue }
      var colCount = [Int](repeating: 0, count: w)
      for yy in y0..<y1 {
        for x in 0..<w where diff(p, (yy * w + x) * 4, bg) <= 12 { colCount[x] += 1 }
      }
      // A column belongs to the panel if a twentieth of the band's rows
      // match: a tall, dark horse can cover nearly a whole column.
      let minCol = max(1, bandH / 20)
      var x = 0
      while x < w {
        guard colCount[x] >= minCol else { x += 1; continue }
        let x0 = x
        while x < w && colCount[x] >= minCol { x += 1 }
        let bandW = x - x0
        if bandW >= w * 8 / 100 {
          let area = bandW * bandH
          if best == nil || area > best!.2 {
            best = (Rect(x: x0, y: y0, w: bandW, h: bandH), bg, area)
          }
        }
      }
    }
  }
  return best.map { ($0.0, $0.1) }
}

func measure(_ p: [UInt8], _ w: Int, _ panel: Rect, _ bg: [Int]) -> (Silhouette?, [UInt8]) {
  let pw = panel.w, ph = panel.h
  var fg = [UInt8](repeating: 0, count: pw * ph)
  var nonBg = 0, weak = 0
  // The settings gear sits in the top-right corner of the panel.
  let gearRows = ph * 15 / 100, gearCols = pw - pw * 12 / 100
  for y in 0..<ph {
    for x in 0..<pw {
      let d = diff(p, ((panel.y + y) * w + panel.x + x) * 4, bg)
      if d > 15 { nonBg += 1; if d <= 60 { weak += 1 } }
      if d > 40 && !(y < gearRows && x >= gearCols) { fg[y * pw + x] = 1 }
    }
  }
  // Connected shapes (4-neighbour); keep the largest as the horse.
  var label = [Int32](repeating: 0, count: pw * ph)
  var sizes: [Int] = [0]
  var stack: [Int] = []
  for start in 0..<(pw * ph) where fg[start] == 1 && label[start] == 0 {
    let id = Int32(sizes.count)
    var n = 0
    label[start] = id
    stack.append(start)
    while let i = stack.popLast() {
      n += 1
      let x = i % pw, y = i / pw
      for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
      where nx >= 0 && nx < pw && ny >= 0 && ny < ph {
        let j = ny * pw + nx
        if fg[j] == 1 && label[j] == 0 { label[j] = id; stack.append(j) }
      }
    }
    sizes.append(n)
  }
  guard sizes.count > 1 else { return (nil, fg) }
  let main = Int32(sizes.indices.dropFirst().max(by: { sizes[$0] < sizes[$1] })!)
  var top = ph, bottom = -1, left = pw, right = -1
  var mask = [UInt8](repeating: 0, count: pw * ph)
  for i in 0..<(pw * ph) where label[i] == main {
    let x = i % pw, y = i / pw
    top = min(top, y); bottom = max(bottom, y); left = min(left, x); right = max(right, x)
    mask[i] = 255
  }
  let area = sizes[Int(main)]
  let stray = sizes.reduce(0, +) - area
  let s = Silhouette(
    top: top, bottom: bottom, left: left, right: right,
    width: right - left + 1, height: bottom - top + 1, area: area, strayPixels: stray,
    weakEdgeFraction: nonBg == 0 ? 0 : Double(weak) / Double(nonBg))
  return (s, mask)
}

// Enlarged, high-contrast copy for short values: the game's light text on a
// dark panel becomes black on white, with a white margin around it.
func contrast(_ crop: CGImage, _ scale: Int) -> CGImage {
  let w = crop.width * scale, h = crop.height * scale, pad = 24 * scale
  var gray = [UInt8](repeating: 255, count: (w + 2 * pad) * (h + 2 * pad))
  let src = pixels(scaled(crop, w, h))
  for y in 0..<h {
    for x in 0..<w {
      let i = (y * w + x) * 4
      let lum = (Int(src[i]) * 30 + Int(src[i + 1]) * 59 + Int(src[i + 2]) * 11) / 100
      gray[(y + pad) * (w + 2 * pad) + x + pad] = lum > 110 ? 0 : 255
    }
  }
  return gray.withUnsafeMutableBytes { buf in
    CGContext(
      data: buf.baseAddress, width: w + 2 * pad, height: h + 2 * pad, bitsPerComponent: 8,
      bytesPerRow: w + 2 * pad, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!
  }
}

func scaled(_ img: CGImage, _ w: Int, _ h: Int) -> CGImage {
  let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.interpolationQuality = .high
  ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
  return ctx.makeImage()!
}

func readText(_ img: CGImage, _ r: Rect, scale: Int = 1) -> [TextLine] {
  guard r.w > 0, r.h > 0, var crop = img.cropping(to: CGRect(x: r.x, y: r.y, width: r.w, height: r.h))
  else { return [] }
  if scale > 1 { crop = contrast(crop, scale) }
  let req = VNRecognizeTextRequest()
  req.recognitionLevel = .accurate
  req.usesLanguageCorrection = false
  try? VNImageRequestHandler(cgImage: crop, options: [:]).perform([req])
  return (req.results ?? []).compactMap { obs in
    guard let text = obs.topCandidates(1).first?.string else { return nil }
    let b = obs.boundingBox  // normalised, origin bottom-left
    return TextLine(
      text: text,
      x: r.x + Int(b.minX * CGFloat(r.w)), y: r.y + Int((1 - b.maxY) * CGFloat(r.h)),
      w: Int(b.width * CGFloat(r.w)), h: Int(b.height * CGFloat(r.h)))
  }
}

func writePNG(_ img: CGImage, _ path: String) {
  let url = URL(fileURLWithPath: path) as CFURL
  guard let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)
  else { fail("cannot write \(path)") }
  CGImageDestinationAddImage(dest, img, nil)
  if !CGImageDestinationFinalize(dest) { fail("cannot write \(path)") }
}

func writeJPEG(_ img: CGImage, _ path: String) {
  let url = URL(fileURLWithPath: path) as CFURL
  guard let dest = CGImageDestinationCreateWithURL(url, UTType.jpeg.identifier as CFString, 1, nil)
  else { fail("cannot write \(path)") }
  CGImageDestinationAddImage(
    dest, img, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
  if !CGImageDestinationFinalize(dest) { fail("cannot write \(path)") }
}

func writeCrop(_ img: CGImage, _ r: Rect, _ path: String, full: Bool = false) {
  guard let crop = img.cropping(to: CGRect(x: r.x, y: r.y, width: r.w, height: r.h)) else { return }
  let w = full ? r.w : r.w / 2, h = full ? r.h : r.h / 2
  let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.interpolationQuality = .high
  ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
  writeJPEG(ctx.makeImage()!, path)
}

func writeMask(_ mask: [UInt8], _ w: Int, _ h: Int, _ path: String) {
  var m = mask
  let img = m.withUnsafeMutableBytes { buf -> CGImage in
    let ctx = CGContext(
      data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    return ctx.makeImage()!
  }
  writePNG(img, path)
}

let args = CommandLine.arguments
switch args.dropFirst().first {
case "trash":
  guard args.count == 3 else { fail("usage: preview_scan trash <file>") }
  do {
    try FileManager.default.trashItem(at: URL(fileURLWithPath: args[2]), resultingItemURL: nil)
    print("{\"trashed\":true}")
  } catch { fail("cannot move to Trash: \(error.localizedDescription)") }

case "ocr":
  guard args.count >= 4 else { fail("usage: preview_scan ocr <png> x,y,w,h ...") }
  let img = load(args[2])
  let boxes: [[String]] = args.dropFirst(3).map { spec in
    let n = spec.split(separator: ",").compactMap { Int($0) }
    guard n.count == 4 else { fail("bad box \(spec)") }
    let r = Rect(x: max(0, n[0]), y: max(0, n[1]), w: min(n[2], img.width - max(0, n[0])), h: min(n[3], img.height - max(0, n[1])))
    return readText(img, r, scale: 4).sorted { $0.x < $1.x }.map { $0.text }
  }
  print(String(data: try! JSONEncoder().encode(boxes), encoding: .utf8)!)

case "analyze":
  guard args.count == 5 || (args.count == 6 && args[5] == "full")
  else { fail("usage: preview_scan analyze <png> <crop.jpg> <mask.png> [full]") }
  let full = args.count == 6
  let img = load(args[2])
  let w = img.width, h = img.height
  let p = pixels(img)
  var result = Result(
    imageWidth: w, imageHeight: h, panel: nil, background: nil, silhouette: nil,
    panelText: [], infoText: [])
  if let (panel, bg) = findPanel(p, w, h) {
    let (sil, mask) = measure(p, w, panel, bg)
    // The name, breed, parents and stats are listed under the panel and
    // start a little to its left.
    let x0 = max(0, panel.x - panel.w / 5)
    let infoTop = panel.y + panel.h
    let info = Rect(x: x0, y: infoTop, w: panel.x + panel.w - x0, h: min(h - infoTop, panel.h * 12 / 5))
    result = Result(
      imageWidth: w, imageHeight: h, panel: panel, background: bg, silhouette: sil,
      panelText: readText(img, panel), infoText: readText(img, info))
    writeCrop(img, Rect(x: x0, y: panel.y, w: info.w, h: panel.h + info.h), args[3], full: full)
    writeMask(mask, panel.w, panel.h, args[4])
  } else {
    // No plain panel (settings menu open, bright light, or not a preview at
    // all): read the whole image so a stable preview can still be recognised
    // and reported instead of passing as an unrelated screenshot.
    result = Result(
      imageWidth: w, imageHeight: h, panel: nil, background: nil, silhouette: nil,
      panelText: [], infoText: readText(img, Rect(x: 0, y: 0, w: w, h: h)))
  }
  let enc = JSONEncoder()
  enc.outputFormatting = [.sortedKeys]
  print(String(data: try! enc.encode(result), encoding: .utf8)!)

default:
  fail("usage: preview_scan analyze <png> <crop_out> <mask_out> | trash <file>")
}
