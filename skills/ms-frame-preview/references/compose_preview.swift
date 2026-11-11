#!/usr/bin/env swift
// compose_preview.swift
//
// MirrorSnap のフレーム合成 (MSImageUtil.imageByCroppingToSize / ciImageWithCIImage) を
// macOS 上でオフライン再現し、新しいフレーム PNG のプレビュー画像を生成するスクリプト。
//
// 使い方:
//   swift compose_preview.swift --frame <png> [--frame <png> ...] [--frames-dir <dir>]
//        --output-size WxH --out <dir> [--sample solid|guide|both] [--sample-color auto|red|#RRGGBB]
//
// アプリと同じ順序で処理する:
//   サンプル写真 -> 左右反転 (アプリは撮影画像をミラーする) -> aspect fill で outputSize に切り抜き
//   -> フレームを aspect fit で中央に重ねる (source over) -> JPEG 品質 1.0

import Foundation
import CoreImage
import AppKit

// MARK: - 引数解析

enum SampleKind: String {
    case solid, guide, both
}

enum SampleColorSpec {
    case auto
    case fixed(NSColor)
}

struct Options {
    var framePaths: [String] = []
    var outputSize = CGSize.zero
    var outDir = ""
    var sample: SampleKind = .both
    var sampleColor: SampleColorSpec = .auto
}

func printUsage() {
    let usage = """
    Usage: swift compose_preview.swift --frame <png> [--frame <png> ...] [--frames-dir <dir>]
           --output-size WxH --out <dir> [--sample solid|guide|both] [--sample-color auto|red|#RRGGBB]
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
    let r = CGFloat((value >> 16) & 0xFF) / 255.0
    let g = CGFloat((value >> 8) & 0xFF) / 255.0
    let b = CGFloat(value & 0xFF) / 255.0
    return NSColor(deviceRed: r, green: g, blue: b, alpha: 1)
}

func parseOptions(_ args: [String]) -> Options {
    var options = Options()
    var i = 0
    func value(for flag: String) -> String {
        i += 1
        guard i < args.count else { usageError("missing value for \(flag)") }
        return args[i]
    }
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--frame":
            options.framePaths.append(value(for: arg))
        case "--frames-dir":
            let dir = value(for: arg)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else {
                usageError("cannot read directory: \(dir)")
            }
            let pngs = names.filter { $0.lowercased().hasSuffix(".png") }.sorted()
            options.framePaths.append(contentsOf: pngs.map { (dir as NSString).appendingPathComponent($0) })
        case "--output-size":
            let text = value(for: arg)
            let parts = text.lowercased().split(separator: "x")
            guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 else {
                usageError("bad --output-size: \(text) (expected WxH)")
            }
            options.outputSize = CGSize(width: w, height: h)
        case "--out":
            options.outDir = value(for: arg)
        case "--sample":
            let text = value(for: arg)
            guard let kind = SampleKind(rawValue: text) else { usageError("bad --sample: \(text)") }
            options.sample = kind
        case "--sample-color":
            let text = value(for: arg)
            if text == "auto" {
                options.sampleColor = .auto
            } else if text == "red" {
                options.sampleColor = .fixed(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1))
            } else if let color = parseHexColor(text) {
                options.sampleColor = .fixed(color)
            } else {
                usageError("bad --sample-color: \(text)")
            }
        case "-h", "--help":
            printUsage()
            exit(0)
        default:
            usageError("unknown argument: \(arg)")
        }
        i += 1
    }
    if options.framePaths.isEmpty { usageError("no frames given (--frame or --frames-dir)") }
    if options.outputSize == .zero { usageError("--output-size is required") }
    if options.outDir.isEmpty { usageError("--out is required") }
    return options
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

/// フレームを aspect fit で写真サイズに合わせ中央に重ねる
func ciImageWithCIImage(ciImage: CIImage, ciFrameImage: CIImage) -> CIImage {
    let scale = min(ciImage.extent.size.width / ciFrameImage.extent.size.width,
                    ciImage.extent.size.height / ciFrameImage.extent.size.height)
    var frame = ciFrameImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let tx = (ciImage.extent.size.width - frame.extent.size.width) * 0.5
    let ty = (ciImage.extent.size.height - frame.extent.size.height) * 0.5
    frame = frame.transformed(by: CGAffineTransform(translationX: tx, y: ty))
    return frame.composited(over: ciImage)
}

/// アプリは撮影画像を左右反転してから合成する
func mirrored(_ image: CIImage) -> CIImage {
    let w = image.extent.width
    let t = CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -w, y: 0)
    return image.transformed(by: t)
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

    // 透過率: 縮小した CGImage のアルファを直接読む (alpha < 0.5 を透明とみなす)
    let thumbW = 256
    let thumbH = max(1, Int(Double(thumbW) * image.extent.height / image.extent.width))
    let scale = CGFloat(thumbW) / image.extent.width
    let thumb = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    var transparent = 0.0
    var rSum = 0.0, gSum = 0.0, bSum = 0.0, aSum = 0.0
    if let cg = ciContext.createCGImage(thumb, from: CGRect(x: 0, y: 0, width: thumbW, height: thumbH)) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: thumbW * thumbH * 4)
        if let ctx = CGContext(data: &pixels, width: thumbW, height: thumbH, bitsPerComponent: 8,
                               bytesPerRow: thumbW * 4, space: colorSpace,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: thumbW, height: thumbH))
            var count = 0
            for p in stride(from: 0, to: pixels.count, by: 4) {
                let a = Double(pixels[p + 3]) / 255.0
                if a < 0.5 { count += 1 }
                // 不透明ピクセルの平均色 (premultiplied を alpha で戻す)
                if a > 0 {
                    rSum += Double(pixels[p]) / 255.0
                    gSum += Double(pixels[p + 1]) / 255.0
                    bSum += Double(pixels[p + 2]) / 255.0
                    aSum += a
                }
            }
            transparent = Double(count) / Double(thumbW * thumbH)
        }
    }
    let average: NSColor
    if aSum > 0 {
        average = NSColor(deviceRed: rSum / aSum, green: gSum / aSum, blue: bSum / aSum, alpha: 1)
    } else {
        average = NSColor(deviceWhite: 0.5, alpha: 1)
    }
    let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    return FrameInfo(name: name, image: image, size: image.extent.size,
                     transparentFraction: transparent, averageColor: average)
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

// MARK: - サンプル画像生成 (3:4 縦)

let sampleSize = CGSize(width: 1536, height: 2048)

func makeBitmapContext(_ size: CGSize) -> CGContext {
    let w = Int(size.width), h = Int(size.height)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fail("cannot create bitmap context \(w)x\(h)")
    }
    return ctx
}

func makeSolidSample(color: NSColor) -> CIImage {
    let ctx = makeBitmapContext(sampleSize)
    ctx.setFillColor(color.cgColor)
    ctx.fill(CGRect(origin: .zero, size: sampleSize))
    guard let cg = ctx.makeImage() else { fail("cannot render solid sample") }
    return CIImage(cgImage: cg)
}

/// 斜めグラデーション + グリッド + 巨大ラベル (L / R / TOP) + 白枠
func makeGuideSample(color: NSColor) -> CIImage {
    let ctx = makeBitmapContext(sampleSize)
    let w = sampleSize.width, h = sampleSize.height
    let base = color.usingColorSpace(.deviceRGB) ?? color
    let dark = NSColor(deviceHue: base.hueComponent, saturation: base.saturationComponent,
                       brightness: base.brightnessComponent * 0.35, alpha: 1)
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [base.cgColor, dark.cgColor] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    }
    // グリッド (1/8 ごと)
    ctx.setStrokeColor(NSColor(deviceWhite: 1, alpha: 0.35).cgColor)
    ctx.setLineWidth(3)
    for i in 1..<8 {
        let x = w * CGFloat(i) / 8, y = h * CGFloat(i) / 8
        ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: h))
        ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: w, y: y))
    }
    ctx.strokePath()
    // 白枠
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(12)
    ctx.stroke(CGRect(x: 6, y: 6, width: w - 12, height: h - 12))

    // ラベル描画 (AppKit の描画をこの CGContext に向ける)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    func drawLabel(_ text: String, fontSize: CGFloat, center: CGPoint) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: fontSize),
            .foregroundColor: NSColor.white,
            .strokeColor: NSColor.black,
            .strokeWidth: -6,
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        str.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
    }
    drawLabel("L", fontSize: 520, center: CGPoint(x: w / 6, y: h / 2))
    drawLabel("R", fontSize: 520, center: CGPoint(x: w * 5 / 6, y: h / 2))
    drawLabel("TOP", fontSize: 260, center: CGPoint(x: w / 2, y: h * 0.79))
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

func renderComposite(sample: CIImage, frame: FrameInfo, outputSize: CGSize) -> CGImage {
    var photo = mirrored(sample)
    photo = imageByCroppingToSize(image: photo, size: outputSize)
    let composed = ciImageWithCIImage(ciImage: photo, ciFrameImage: frame.image)
    guard let cg = ciContext.createCGImage(composed, from: CGRect(origin: .zero, size: outputSize)) else {
        fail("cannot render composite for \(frame.name)")
    }
    return cg
}

struct OutputEntry {
    let path: String
    let cgImage: CGImage
    let label: String
}

func writeContactSheet(entries: [OutputEntry], to path: String) {
    let thumbW: CGFloat = 600, padding: CGFloat = 16, labelH: CGFloat = 24
    let columns = entries.count > 1 ? 2 : 1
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
    var yTop = sheetH - padding  // CG 座標は下原点なので上から詰めていく
    for r in 0..<rows {
        for c in 0..<columns {
            let index = r * columns + c
            guard index < entries.count else { break }
            let entry = entries[index]
            let imgH = thumbW * CGFloat(entry.cgImage.height) / CGFloat(entry.cgImage.width)
            let x = padding + CGFloat(c) * (thumbW + padding)
            let imgRect = CGRect(x: x, y: yTop - imgH, width: thumbW, height: imgH)
            ctx.interpolationQuality = .high
            ctx.draw(entry.cgImage, in: imgRect)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14),
                                                        .foregroundColor: NSColor.black]
            NSAttributedString(string: entry.label, attributes: attrs)
                .draw(at: CGPoint(x: x, y: yTop - imgH - labelH + 4))
        }
        yTop -= rowHeights[r] + padding
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let cg = ctx.makeImage() else { fail("cannot render contact sheet") }
    writeJPEG(cg, to: path)
}

func writeIndexHTML(entries: [OutputEntry], to path: String) {
    var html = "<!doctype html><html><head><meta charset=\"utf-8\"><title>Frame preview</title>"
    html += "<style>body{font-family:sans-serif;background:#eee;padding:16px}figure{display:inline-block;margin:8px;background:#fff;padding:8px}img{max-width:600px;display:block}figcaption{font-size:13px;margin-top:4px}</style>"
    html += "</head><body><h1>MirrorSnap frame preview</h1>"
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

var entries: [OutputEntry] = []
let sizeText = "\(Int(options.outputSize.width))x\(Int(options.outputSize.height))"

for path in options.framePaths {
    let frame = loadFrame(path: path)
    let color: NSColor
    switch options.sampleColor {
    case .auto: color = autoSampleColor(for: frame)
    case .fixed(let c): color = c
    }
    let frameSizeText = "\(Int(frame.size.width))x\(Int(frame.size.height))"
    print("FRAME:\(frame.name)|SIZE:\(frameSizeText)|ALPHA_TRANSPARENT:\(String(format: "%.1f", frame.transparentFraction * 100))|SAMPLE_COLOR:\(hexString(color))")
    if frame.transparentFraction < 0.01 {
        print("WARN:\(frame.name) has no transparent area (photo will be fully covered)")
    }

    var variants: [(String, CIImage)] = []
    if options.sample == .solid || options.sample == .both { variants.append(("solid", makeSolidSample(color: color))) }
    if options.sample == .guide || options.sample == .both { variants.append(("guide", makeGuideSample(color: color))) }

    for (suffix, sample) in variants {
        let cg = renderComposite(sample: sample, frame: frame, outputSize: options.outputSize)
        let fileName = "\(frame.name)_\(suffix).jpg"
        let outPath = (options.outDir as NSString).appendingPathComponent(fileName)
        writeJPEG(cg, to: outPath)
        print("OUTPUT:\(outPath)")
        entries.append(OutputEntry(path: outPath, cgImage: cg, label: "\(fileName)  \(sizeText)  frame \(frameSizeText)"))
    }
}

let sheetPath = (options.outDir as NSString).appendingPathComponent("contact_sheet.jpg")
writeContactSheet(entries: entries, to: sheetPath)
print("SHEET:\(sheetPath)")

let indexPath = (options.outDir as NSString).appendingPathComponent("index.html")
writeIndexHTML(entries: entries, to: indexPath)
print("INDEX:\(indexPath)")
