#!/usr/bin/env swift
// compose_fourcut_preview.swift
//
// MirrorSnap の 4cut 合成 (MSComposerFourCut) を macOS 上でオフライン再現し、
// 新しいフレーム PNG で 4 枚のサンプル写真がどう配置されるかを確認するスクリプト。
//
// 使い方:
//   swift compose_fourcut_preview.swift --frame <png> [--frame ...] --result-size WxH --output-size WxH --out <dir>
//        --layout strip --drawable WxH --offset-y N --margin-y N [--order photo-over|frame-over]
//      | --layout grid --cell X,Y,W,H --cell X,Y,W,H --cell X,Y,W,H --cell X,Y,W,H [--base-color #RRGGBB]
//        [--sample solid|guide|both] [--sample-color auto|red|#RRGGBB] [--show-windows]
//
// レイアウト:
//   strip = main の MSComposerFourCut.compose (KG ハーフ縦 1 列)。drawable / offsetY / marginY は
//           MSComposerFourCut.swift の定数、order は写真とフレームの重ね順 (photo-over = main 既定)
//   grid  = fourcut_cell_layout.patch で追加する composeWithCellRects。cell は resultSize 座標系、左上原点
//
// アプリと同じ順序で処理する: サンプル写真 -> 左右反転 -> aspect fill で切り抜き -> 配置 -> フレームと合成
// -> resultSize で crop -> JPEG 品質 1.0。frame_clear (透明) の重ね合わせは見た目に影響しないので省略する。

import Foundation
import CoreImage
import AppKit

// MARK: - 引数解析

enum SampleKind: String { case solid, guide, both }
enum SampleColorSpec { case auto, fixed(NSColor) }
enum Layout: String { case strip, grid }
enum Order: String { case photoOver = "photo-over", frameOver = "frame-over" }

struct Options {
    var framePaths: [String] = []
    var resultSize = CGSize.zero
    var outputSize = CGSize.zero
    var outDir = ""
    var layout: Layout? = nil
    var drawable = CGSize.zero
    var offsetY: CGFloat = 0
    var marginY: CGFloat = 0
    var order: Order = .photoOver
    var cells: [CGRect] = []
    var baseColor: NSColor? = nil
    var sample: SampleKind = .both
    var sampleColor: SampleColorSpec = .auto
    var showWindows = false
}

func printUsage() {
    let usage = """
    Usage: swift compose_fourcut_preview.swift --frame <png> [--frame ...] --result-size WxH --output-size WxH --out <dir>
           --layout strip --drawable WxH --offset-y N --margin-y N [--order photo-over|frame-over]
         | --layout grid --cell X,Y,W,H (x4) [--base-color #RRGGBB]
           [--sample solid|guide|both] [--sample-color auto|red|#RRGGBB] [--show-windows]
    """
    FileHandle.standardError.write((usage + "\n").data(using: .utf8)!)
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(("ERROR: " + message + "\n").data(using: .utf8)!)
    exit(code)
}

func usageError(_ message: String) -> Never {
    FileHandle.standardError.write(("ERROR: " + message + "\n").data(using: .utf8)!)
    printUsage()
    exit(2)
}

func parseHexColor(_ text: String) -> NSColor? {
    var hex = text
    if hex.hasPrefix("#") { hex.removeFirst() }
    guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
    return NSColor(deviceRed: CGFloat((value >> 16) & 0xFF) / 255.0, green: CGFloat((value >> 8) & 0xFF) / 255.0,
                   blue: CGFloat(value & 0xFF) / 255.0, alpha: 1)
}

func parseSize(_ text: String, flag: String) -> CGSize {
    let parts = text.lowercased().split(separator: "x")
    guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 else {
        usageError("bad \(flag): \(text) (expected WxH)")
    }
    return CGSize(width: w, height: h)
}

func parseOptions(_ args: [String]) -> Options {
    var o = Options()
    var i = 0
    func value(for flag: String) -> String {
        i += 1
        guard i < args.count else { usageError("missing value for \(flag)") }
        return args[i]
    }
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--frame": o.framePaths.append(value(for: arg))
        case "--result-size": o.resultSize = parseSize(value(for: arg), flag: arg)
        case "--output-size": o.outputSize = parseSize(value(for: arg), flag: arg)
        case "--out": o.outDir = value(for: arg)
        case "--layout":
            let t = value(for: arg)
            guard let l = Layout(rawValue: t) else { usageError("bad --layout: \(t)") }
            o.layout = l
        case "--drawable": o.drawable = parseSize(value(for: arg), flag: arg)
        case "--offset-y":
            let t = value(for: arg); guard let v = Double(t) else { usageError("bad --offset-y: \(t)") }
            o.offsetY = CGFloat(v)
        case "--margin-y":
            let t = value(for: arg); guard let v = Double(t) else { usageError("bad --margin-y: \(t)") }
            o.marginY = CGFloat(v)
        case "--order":
            let t = value(for: arg)
            guard let v = Order(rawValue: t) else { usageError("bad --order: \(t)") }
            o.order = v
        case "--cell":
            let t = value(for: arg)
            let p = t.split(separator: ",").compactMap { Double($0) }
            guard p.count == 4, p[2] > 0, p[3] > 0 else { usageError("bad --cell: \(t) (expected X,Y,W,H)") }
            o.cells.append(CGRect(x: p[0], y: p[1], width: p[2], height: p[3]))
        case "--base-color":
            let t = value(for: arg)
            guard let c = parseHexColor(t) else { usageError("bad --base-color: \(t)") }
            o.baseColor = c
        case "--sample":
            let t = value(for: arg)
            guard let k = SampleKind(rawValue: t) else { usageError("bad --sample: \(t)") }
            o.sample = k
        case "--sample-color":
            let t = value(for: arg)
            if t == "auto" { o.sampleColor = .auto }
            else if t == "red" { o.sampleColor = .fixed(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)) }
            else if let c = parseHexColor(t) { o.sampleColor = .fixed(c) }
            else { usageError("bad --sample-color: \(t)") }
        case "--show-windows": o.showWindows = true
        case "-h", "--help": printUsage(); exit(0)
        default: usageError("unknown argument: \(arg)")
        }
        i += 1
    }
    if o.framePaths.isEmpty { usageError("no frames given (--frame)") }
    if o.resultSize == .zero { usageError("--result-size is required") }
    if o.outDir.isEmpty { usageError("--out is required") }
    guard let layout = o.layout else { usageError("--layout strip|grid is required") }
    switch layout {
    case .strip:
        if o.outputSize == .zero { usageError("--output-size is required for strip") }
        if o.drawable == .zero { usageError("--drawable is required for strip") }
    case .grid:
        if o.cells.count != 4 { usageError("grid needs exactly 4 --cell (got \(o.cells.count))") }
        if o.outputSize == .zero { o.outputSize = o.cells[0].size }
    }
    return o
}

// MARK: - アプリと同じ合成ロジック (MSImageUtil より移植)

/// 写真を aspect fill で size に拡大し中央で切り抜く
func imageByCroppingToSize(image: CIImage, size: CGSize) -> CIImage {
    let scale = max(size.width / image.extent.size.width, size.height / image.extent.size.height)
    var result = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let tx = (size.width - result.extent.size.width) * 0.5
    let ty = (size.height - result.extent.size.height) * 0.5
    result = result.transformed(by: CGAffineTransform(translationX: tx, y: ty))
    return result.cropped(to: CGRect(x: 0, y: 0, width: size.width, height: size.height))
}

/// アプリは撮影画像を左右反転してから合成する
func mirrored(_ image: CIImage) -> CIImage {
    let w = image.extent.width
    let t = CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -w, y: 0)
    return image.transformed(by: t)
}

/// MSComposerFourCut.compose (main) の縦 1 列レイアウト。cuts は撮影順 (1 枚目が最上段)
func composeStrip(cuts: [CIImage], frame: CIImage, o: Options) -> CIImage {
    let drawableAreaSize = o.drawable
    let totalMarginY = o.marginY * CGFloat(cuts.count - 1)
    var drawableAreaImage = CIImage(color: CIColor.clear).cropped(to: CGRect(origin: .zero, size: drawableAreaSize))
    for (i, captured) in cuts.enumerated() {
        var processed = imageByCroppingToSize(image: captured, size: o.outputSize)
        // frame_clear の重ね合わせ (ciImageWithCIImage) は透明なので省略
        let scaleX = drawableAreaSize.width / processed.extent.size.width
        let scaleY = (drawableAreaSize.height - totalMarginY) / CGFloat(cuts.count) / processed.extent.size.height
        let scale = min(scaleX, scaleY)
        processed = processed.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let x = (drawableAreaSize.width - processed.extent.size.width) * 0.5
        let y = drawableAreaSize.height - (processed.extent.size.height * CGFloat(i + 1) + o.marginY * CGFloat(i))
        drawableAreaImage = processed.transformed(by: CGAffineTransform(translationX: x, y: y)).composited(over: drawableAreaImage)
    }
    let x = (o.resultSize.width - drawableAreaImage.extent.size.width) * 0.5
    let y = o.resultSize.height - drawableAreaImage.extent.size.height - o.offsetY
    let translated = drawableAreaImage.transformed(by: CGAffineTransform(translationX: x, y: y))
    let resultRect = CGRect(origin: .zero, size: o.resultSize)
    switch o.order {
    case .photoOver: return translated.composited(over: frame).cropped(to: resultRect)
    case .frameOver: return frame.composited(over: translated).cropped(to: resultRect)
    }
}

/// composeWithCellRects (fourcut_cell_layout.patch) のセル矩形レイアウト。矩形は左上原点
func composeGrid(cuts: [CIImage], frame: CIImage, o: Options) -> CIImage {
    let resultRect = CGRect(origin: .zero, size: o.resultSize)
    let base = o.baseColor.map { CIColor(cgColor: $0.cgColor) } ?? CIColor.clear
    var composed = CIImage(color: base).cropped(to: resultRect)
    for (i, captured) in cuts.enumerated() {
        guard i < o.cells.count else { break }
        let cell = o.cells[i]
        let processed = imageByCroppingToSize(image: captured, size: cell.size)
        let translateY = o.resultSize.height - cell.origin.y - cell.size.height
        composed = processed.transformed(by: CGAffineTransform(translationX: cell.origin.x, y: translateY)).composited(over: composed)
    }
    return frame.composited(over: composed).cropped(to: resultRect)
}

// MARK: - フレーム解析 (平均色 / 透過率)

let ciContext = CIContext()

struct FrameInfo {
    let name: String
    let image: CIImage
    let size: CGSize
    let transparentFraction: Double
    let averageColor: NSColor
}

func loadFrame(path: String) -> FrameInfo {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else { fail("frame not found: \(path)") }
    guard let image = CIImage(contentsOf: url) else { fail("cannot read PNG: \(path)") }
    let thumbW = 256
    let thumbH = max(1, Int(Double(thumbW) * image.extent.height / image.extent.width))
    let scale = CGFloat(thumbW) / image.extent.width
    let thumb = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    var transparent = 0.0
    var rSum = 0.0, gSum = 0.0, bSum = 0.0, aSum = 0.0
    if let cg = ciContext.createCGImage(thumb, from: CGRect(x: 0, y: 0, width: thumbW, height: thumbH)) {
        var pixels = [UInt8](repeating: 0, count: thumbW * thumbH * 4)
        if let ctx = CGContext(data: &pixels, width: thumbW, height: thumbH, bitsPerComponent: 8,
                               bytesPerRow: thumbW * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: thumbW, height: thumbH))
            var count = 0
            for p in stride(from: 0, to: pixels.count, by: 4) {
                let a = Double(pixels[p + 3]) / 255.0
                if a < 0.5 { count += 1 }
                if a > 0 {
                    rSum += Double(pixels[p]) / 255.0; gSum += Double(pixels[p + 1]) / 255.0
                    bSum += Double(pixels[p + 2]) / 255.0; aSum += a
                }
            }
            transparent = Double(count) / Double(thumbW * thumbH)
        }
    }
    let average = aSum > 0 ? NSColor(deviceRed: rSum / aSum, green: gSum / aSum, blue: bSum / aSum, alpha: 1)
                           : NSColor(deviceWhite: 0.5, alpha: 1)
    let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    return FrameInfo(name: name, image: image, size: image.extent.size, transparentFraction: transparent, averageColor: average)
}

/// 平均色の補色 (フル彩度 / 明度)。灰色寄りや透過過多の場合は赤にフォールバック
func autoSampleColor(for frame: FrameInfo) -> NSColor {
    let red = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)
    if frame.transparentFraction > 0.9 { return red }
    guard let hsb = frame.averageColor.usingColorSpace(.deviceRGB) else { return red }
    if hsb.saturationComponent < 0.15 { return red }
    var hue = hsb.hueComponent + 0.5
    if hue >= 1 { hue -= 1 }
    return NSColor(deviceHue: hue, saturation: 1, brightness: 1, alpha: 1)
}

func hexString(_ color: NSColor) -> String {
    let c = color.usingColorSpace(.deviceRGB) ?? color
    return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)),
                  Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
}

// MARK: - サンプル画像生成 (切り抜きサイズの 2 倍で描く)

func makeBitmapContext(_ size: CGSize) -> CGContext {
    let w = Int(size.width), h = Int(size.height)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fail("cannot create bitmap context \(w)x\(h)")
    }
    return ctx
}

func sampleSize(for cropSize: CGSize) -> CGSize {
    let s = max(1.0, 2048.0 / max(cropSize.width, cropSize.height))
    return CGSize(width: (cropSize.width * s).rounded(), height: (cropSize.height * s).rounded())
}

func makeSolidSample(color: NSColor, cropSize: CGSize, index: Int) -> CIImage {
    let size = sampleSize(for: cropSize)
    let ctx = makeBitmapContext(size)
    // カットごとに明度を少し変えて区別できるようにする
    let base = color.usingColorSpace(.deviceRGB) ?? color
    let c = NSColor(deviceHue: base.hueComponent, saturation: base.saturationComponent,
                    brightness: max(0.3, base.brightnessComponent * (1.0 - 0.15 * CGFloat(index))), alpha: 1)
    ctx.setFillColor(c.cgColor)
    ctx.fill(CGRect(origin: .zero, size: size))
    guard let cg = ctx.makeImage() else { fail("cannot render solid sample") }
    return CIImage(cgImage: cg)
}

/// 斜めグラデーション + グリッド + 巨大なカット番号 + L / R + 白枠
func makeGuideSample(color: NSColor, cropSize: CGSize, index: Int) -> CIImage {
    let size = sampleSize(for: cropSize)
    let ctx = makeBitmapContext(size)
    let w = size.width, h = size.height
    let base = color.usingColorSpace(.deviceRGB) ?? color
    let dark = NSColor(deviceHue: base.hueComponent, saturation: base.saturationComponent,
                       brightness: base.brightnessComponent * 0.35, alpha: 1)
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [base.cgColor, dark.cgColor] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    }
    ctx.setStrokeColor(NSColor(deviceWhite: 1, alpha: 0.35).cgColor)
    ctx.setLineWidth(3)
    for i in 1..<8 {
        let x = w * CGFloat(i) / 8, y = h * CGFloat(i) / 8
        ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: h))
        ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: w, y: y))
    }
    ctx.strokePath()
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(12)
    ctx.stroke(CGRect(x: 6, y: 6, width: w - 12, height: h - 12))

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    func drawLabel(_ text: String, fontSize: CGFloat, center: CGPoint) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: fontSize), .foregroundColor: NSColor.white,
            .strokeColor: NSColor.black, .strokeWidth: -6,
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let s = str.size()
        str.draw(at: CGPoint(x: center.x - s.width / 2, y: center.y - s.height / 2))
    }
    let short = min(w, h)
    drawLabel("\(index + 1)", fontSize: short * 0.6, center: CGPoint(x: w / 2, y: h / 2))
    drawLabel("L", fontSize: short * 0.22, center: CGPoint(x: w * 0.12, y: h * 0.5))
    drawLabel("R", fontSize: short * 0.22, center: CGPoint(x: w * 0.88, y: h * 0.5))
    drawLabel("TOP", fontSize: short * 0.14, center: CGPoint(x: w / 2, y: h * 0.88))
    NSGraphicsContext.restoreGraphicsState()
    guard let cg = ctx.makeImage() else { fail("cannot render guide sample") }
    return CIImage(cgImage: cg)
}

// MARK: - 出力

func writeJPEG(_ cgImage: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 1.0]) else {
        fail("cannot encode JPEG: \(path)")
    }
    do { try data.write(to: URL(fileURLWithPath: path)) } catch { fail("cannot write \(path): \(error)") }
}

/// セル矩形 (左上原点) を半透明の線で重ねる
func overlayWindows(_ cgImage: CGImage, rects: [CGRect]) -> CGImage {
    let w = cgImage.width, h = cgImage.height
    let ctx = makeBitmapContext(CGSize(width: w, height: h))
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setStrokeColor(NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 0.9).cgColor)
    ctx.setLineWidth(2)
    for r in rects {
        ctx.stroke(CGRect(x: r.origin.x, y: CGFloat(h) - r.origin.y - r.size.height, width: r.size.width, height: r.size.height))
    }
    guard let out = ctx.makeImage() else { fail("cannot render window overlay") }
    return out
}

struct OutputEntry {
    let path: String
    let cgImage: CGImage
    let label: String
}

func writeContactSheet(entries: [OutputEntry], to path: String) {
    let thumbW: CGFloat = 480, padding: CGFloat = 16, labelH: CGFloat = 24
    let columns = min(3, max(1, entries.count))
    let rows = (entries.count + columns - 1) / columns
    let cellHeights = entries.map { thumbW * CGFloat($0.cgImage.height) / CGFloat($0.cgImage.width) + labelH }
    var rowHeights: [CGFloat] = []
    for r in 0..<rows {
        let slice = cellHeights[(r * columns)..<min((r + 1) * columns, entries.count)]
        rowHeights.append(slice.max() ?? 0)
    }
    let sheetW = padding + CGFloat(columns) * (thumbW + padding)
    let sheetH = padding + rowHeights.reduce(0) { $0 + $1 + padding }
    let ctx = makeBitmapContext(CGSize(width: ceil(sheetW), height: ceil(sheetH)))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    var yTop = sheetH - padding
    for r in 0..<rows {
        for c in 0..<columns {
            let index = r * columns + c
            guard index < entries.count else { break }
            let entry = entries[index]
            let imgH = thumbW * CGFloat(entry.cgImage.height) / CGFloat(entry.cgImage.width)
            let x = padding + CGFloat(c) * (thumbW + padding)
            ctx.interpolationQuality = .high
            ctx.draw(entry.cgImage, in: CGRect(x: x, y: yTop - imgH, width: thumbW, height: imgH))
            NSAttributedString(string: entry.label, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.black])
                .draw(at: CGPoint(x: x, y: yTop - imgH - labelH + 4))
        }
        yTop -= rowHeights[r] + padding
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let cg = ctx.makeImage() else { fail("cannot render contact sheet") }
    writeJPEG(cg, to: path)
}

func writeIndexHTML(entries: [OutputEntry], to path: String) {
    var html = "<!doctype html><html><head><meta charset=\"utf-8\"><title>4cut frame preview</title>"
    html += "<style>body{font-family:sans-serif;background:#eee;padding:16px}figure{display:inline-block;margin:8px;background:#fff;padding:8px;vertical-align:top}img{max-width:480px;display:block}figcaption{font-size:13px;margin-top:4px}</style>"
    html += "</head><body><h1>MirrorSnap 4cut frame preview</h1><p>\(layoutText)</p>"
    for entry in entries {
        let name = (entry.path as NSString).lastPathComponent
        html += "<figure><img src=\"\(name)\" alt=\"\(name)\"><figcaption>\(entry.label)</figcaption></figure>"
    }
    html += "</body></html>"
    do { try html.write(toFile: path, atomically: true, encoding: .utf8) } catch { fail("cannot write \(path)") }
}

// MARK: - メイン

let options = parseOptions(Array(CommandLine.arguments.dropFirst()))
do {
    try FileManager.default.createDirectory(atPath: options.outDir, withIntermediateDirectories: true)
} catch {
    fail("cannot create output directory \(options.outDir): \(error)")
}

let layout = options.layout!
let resultRect = CGRect(origin: .zero, size: options.resultSize)
let resultText = "\(Int(options.resultSize.width))x\(Int(options.resultSize.height))"
var layoutText: String
var windowRects: [CGRect] = []
switch layout {
case .strip:
    let m = options.marginY, cutsCount: CGFloat = 4
    let cellH = (options.drawable.height - m * (cutsCount - 1)) / cutsCount
    let scale = min(options.drawable.width / options.outputSize.width, cellH / options.outputSize.height)
    let w = options.outputSize.width * scale, h = options.outputSize.height * scale
    let x0 = (options.resultSize.width - options.drawable.width) * 0.5 + (options.drawable.width - w) * 0.5
    for i in 0..<4 {
        windowRects.append(CGRect(x: x0, y: options.offsetY + CGFloat(i) * (h + m), width: w, height: h))
    }
    layoutText = "strip drawable \(Int(options.drawable.width))x\(Int(options.drawable.height)) offsetY \(Int(options.offsetY)) marginY \(Int(options.marginY)) \(options.order.rawValue)"
    print("LAYOUT:strip|drawable=\(Int(options.drawable.width))x\(Int(options.drawable.height))|offsetY=\(Int(options.offsetY))|marginY=\(Int(options.marginY))|order=\(options.order.rawValue)|cutScale=\(String(format: "%.4f", scale))|cut=\(Int(w.rounded()))x\(Int(h.rounded()))")
    if abs(scale * options.outputSize.width - options.drawable.width) > 0.5 || abs(scale * options.outputSize.height - cellH) > 0.5 {
        print("WARN:outputSize ratio differs from cell ratio (\(Int(options.drawable.width))x\(String(format: "%.1f", cellH))); cuts shrink and drift upward")
    }
case .grid:
    windowRects = options.cells
    layoutText = "grid " + options.cells.map { "(\(Int($0.origin.x)),\(Int($0.origin.y)),\(Int($0.size.width)),\(Int($0.size.height)))" }.joined(separator: " ")
    print("LAYOUT:grid|cells=" + options.cells.map { "\(Int($0.origin.x)),\(Int($0.origin.y)),\(Int($0.size.width)),\(Int($0.size.height))" }.joined(separator: ";") + "|baseColor=\(options.baseColor.map(hexString) ?? "none")")
    for (i, c) in options.cells.enumerated() where !resultRect.contains(c) {
        print("WARN:cell \(i + 1) extends outside resultSize")
    }
}

var entries: [OutputEntry] = []
for path in options.framePaths {
    let frame = loadFrame(path: path)
    let color: NSColor
    switch options.sampleColor {
    case .auto: color = autoSampleColor(for: frame)
    case .fixed(let c): color = c
    }
    let frameSizeText = "\(Int(frame.size.width))x\(Int(frame.size.height))"
    print("FRAME:\(frame.name)|SIZE:\(frameSizeText)|ALPHA_TRANSPARENT:\(String(format: "%.1f", frame.transparentFraction * 100))|SAMPLE_COLOR:\(hexString(color))")
    if frame.size != options.resultSize {
        print("WARN:\(frame.name) size \(frameSizeText) != resultSize \(resultText) (the app does not scale the frame; it is cropped)")
    }
    if layout == .grid && frame.transparentFraction < 0.01 {
        print("WARN:\(frame.name) has no transparent area; in grid layout the frame covers all photos")
    }
    if layout == .strip && options.order == .frameOver && frame.transparentFraction < 0.01 {
        print("WARN:\(frame.name) has no transparent area; with frame-over the frame covers all photos")
    }

    var variants: [(String, (Int) -> CIImage)] = []
    let cropSize = layout == .strip ? options.outputSize : options.cells[0].size
    if options.sample == .solid || options.sample == .both {
        variants.append(("solid", { makeSolidSample(color: color, cropSize: cropSize, index: $0) }))
    }
    if options.sample == .guide || options.sample == .both {
        variants.append(("guide", { makeGuideSample(color: color, cropSize: cropSize, index: $0) }))
    }

    for (suffix, maker) in variants {
        let cuts = (0..<4).map { mirrored(maker($0)) }
        let composed: CIImage
        switch layout {
        case .strip: composed = composeStrip(cuts: cuts, frame: frame.image, o: options)
        case .grid: composed = composeGrid(cuts: cuts, frame: frame.image, o: options)
        }
        guard let cg = ciContext.createCGImage(composed, from: resultRect) else { fail("cannot render \(frame.name)") }
        let fileName = "\(frame.name)_\(suffix).jpg"
        let outPath = (options.outDir as NSString).appendingPathComponent(fileName)
        writeJPEG(cg, to: outPath)
        print("OUTPUT:\(outPath)")
        entries.append(OutputEntry(path: outPath, cgImage: cg, label: "\(fileName)  \(resultText)"))
        if options.showWindows && suffix == variants.last!.0 {
            let overlaid = overlayWindows(cg, rects: windowRects)
            let winName = "\(frame.name)_windows.jpg"
            let winPath = (options.outDir as NSString).appendingPathComponent(winName)
            writeJPEG(overlaid, to: winPath)
            print("OUTPUT:\(winPath)")
            entries.append(OutputEntry(path: winPath, cgImage: overlaid, label: "\(winName)  cells in green"))
        }
    }
}

let sheetPath = (options.outDir as NSString).appendingPathComponent("contact_sheet.jpg")
writeContactSheet(entries: entries, to: sheetPath)
print("SHEET:\(sheetPath)")
let indexPath = (options.outDir as NSString).appendingPathComponent("index.html")
writeIndexHTML(entries: entries, to: indexPath)
print("INDEX:\(indexPath)")
