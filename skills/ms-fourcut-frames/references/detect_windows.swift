#!/usr/bin/env swift
// detect_windows.swift
//
// 4cut 用フレーム PNG の透過窓 (alpha がほぼ 0 の領域) を検出し、MSFourCut / MSComposerFourCut に
// 設定するレイアウト値を提案するスクリプト。
//
// 使い方:
//   swift detect_windows.swift --frame <png> [--bleed 2] [--alpha-threshold 16] [--cuts 4]
//
// 出力 (すべて左上原点、半開区間 = X..X+W-1 が窓の画素):
//   WINDOW:<i>|X:|Y:|W:|H:               実測の窓矩形 (行優先: 左上 -> 右上 -> 左下 -> 右下)
//   GRID:rows=R|cols=C|uniform=yes/no    窓の並び。uniform は幅 / 高さ / 隙間が 2px 以内で揃っているか
//   CELL:<i>|X:|Y:|W:|H:                 同じ行 / 列で範囲を揃え bleed 分だけ外側に広げた矩形 (fourCutCellRects 用)
//   CELLS:regularized=yes/no             yes なら装飾に隠れて実測が欠けた窓があり、格子の範囲に補正した
//   LAYOUT:drawable=WxH|offsetY=N|marginY=N|cell=WxH|centered=yes/no|adjusted=yes/no
//                                        縦 1 列 (rows=cuts, cols=1) のときだけ。MSComposerFourCut の定数用
//   BASECOLOR:#RRGGBB|share=P            画像外周 2% 帯の不透明画素の最頻色と、その占める割合 % (baseColor の提案値。
//                                        グラデーション地なら share が小さくなるので参考程度)
//   DETECT:none|reason=...               窓が検出できない (no-alpha / found=N)。終了コードは 0
//
// 検出方法: 透過画素を含む行の連続区間 (行バンド) を取り、各バンド内で透過画素を含む列の連続区間
// (列バンド) を取る。装飾が窓の縁に少し食い込んでいても拾えるよう、区間は 1px の途切れを許容しない
// 代わりに、バンド内の透過画素数が幅 (高さ) の 5% 未満の行 (列) は無視する。

import Foundation
import CoreGraphics
import ImageIO

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(("ERROR: " + message + "\n").data(using: .utf8)!)
    exit(code)
}

// MARK: - 引数解析

var framePath = ""
var bleed = 2
var alphaThreshold = 16
var cuts = 4
var args = Array(CommandLine.arguments.dropFirst())
var i = 0
func value(for flag: String) -> String {
    i += 1
    guard i < args.count else { fail("missing value for \(flag)", code: 2) }
    return args[i]
}
while i < args.count {
    switch args[i] {
    case "--frame": framePath = value(for: "--frame")
    case "--bleed": bleed = Int(value(for: "--bleed")) ?? -1
    case "--alpha-threshold": alphaThreshold = Int(value(for: "--alpha-threshold")) ?? -1
    case "--cuts": cuts = Int(value(for: "--cuts")) ?? -1
    case "-h", "--help":
        print("Usage: swift detect_windows.swift --frame <png> [--bleed 2] [--alpha-threshold 16] [--cuts 4]")
        exit(0)
    default: fail("unknown argument: \(args[i])", code: 2)
    }
    i += 1
}
if framePath.isEmpty { fail("--frame is required", code: 2) }
if bleed < 0 || alphaThreshold < 0 || alphaThreshold > 255 || cuts < 1 { fail("bad numeric option", code: 2) }

// MARK: - 画像読み込み (非 premultiplied RGBA、上原点)

guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: framePath) as CFURL, nil),
      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fail("cannot read PNG: \(framePath)")
}
let width = cgImage.width, height = cgImage.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
guard let ctx = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fail("cannot create bitmap context")
}
// CGContext の描画座標は左下原点だが、ビットマップのメモリ上の行順は上から下なので
// pixels[(y * width + x) * 4] がそのまま上原点の (x, y) になる
ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
@inline(__always) func alpha(_ x: Int, _ yTop: Int) -> Int {
    return Int(pixels[(yTop * width + x) * 4 + 3])
}

print("IMAGE:\(framePath)|W:\(width)|H:\(height)|ALPHA_CHANNEL:\(cgImage.alphaInfo == .none || cgImage.alphaInfo == .noneSkipLast || cgImage.alphaInfo == .noneSkipFirst ? "no" : "yes")")

// MARK: - 地色 (外周 2% 帯の不透明画素の最頻色、16 階調に量子化)

do {
    let band = max(1, Int(Double(min(width, height)) * 0.02))
    var hist: [UInt32: Int] = [:]
    for y in 0..<height {
        for x in 0..<width {
            let onEdge = x < band || y < band || x >= width - band || y >= height - band
            if !onEdge { continue }
            let a = alpha(x, y)
            if a < 250 { continue }
            let p = (y * width + x) * 4
            let key = (UInt32(pixels[p]) << 16) | (UInt32(pixels[p + 1]) << 8) | UInt32(pixels[p + 2])
            hist[key, default: 0] += 1
        }
    }
    if let (key, count) = hist.max(by: { $0.value < $1.value }) {
        let total = hist.values.reduce(0, +)
        print(String(format: "BASECOLOR:#%06X|share=%.1f", key, Double(count) / Double(max(1, total)) * 100))
    } else {
        print("BASECOLOR:none")
    }
}

// MARK: - 透過窓の検出

// 行ごとの透過画素数
var rowCounts = [Int](repeating: 0, count: height)
var totalTransparent = 0
for y in 0..<height {
    var c = 0
    for x in 0..<width where alpha(x, y) < alphaThreshold { c += 1 }
    rowCounts[y] = c
    totalTransparent += c
}
if totalTransparent == 0 {
    print("DETECT:none|reason=no-alpha")
    exit(0)
}

/// counts[i] >= minCount となる連続区間 [start, end) を列挙する
func bands(_ counts: [Int], minCount: Int) -> [(Int, Int)] {
    var result: [(Int, Int)] = []
    var start = -1
    for (idx, c) in counts.enumerated() {
        if c >= minCount {
            if start < 0 { start = idx }
        } else if start >= 0 {
            result.append((start, idx)); start = -1
        }
    }
    if start >= 0 { result.append((start, counts.count)) }
    return result
}

struct Rect { var x: Int; var y: Int; var w: Int; var h: Int }
var windows: [Rect] = []
var windowRow: [Int] = []      // 各窓が属する行バンドの番号
var windowCol: [Int] = []      // 各窓の行内での列番号
var rowsFound = 0
let rowBands = bands(rowCounts, minCount: max(1, width / 20))
for (y0, y1) in rowBands {
    // バンド内の列ごとの透過画素数
    var colCounts = [Int](repeating: 0, count: width)
    for y in y0..<y1 {
        for x in 0..<width where alpha(x, y) < alphaThreshold { colCounts[x] += 1 }
    }
    let colBands = bands(colCounts, minCount: max(1, (y1 - y0) / 20))
    if colBands.isEmpty { continue }
    rowsFound += 1
    for (c, (x0, x1)) in colBands.enumerated() {
        windowRow.append(rowsFound - 1); windowCol.append(c)
        // この列バンド内で実際に透過している行範囲に詰める (バンド内で高さが違う窓への対応)
        var top = y1, bottom = y0
        for y in y0..<y1 {
            var any = false
            for x in x0..<x1 where alpha(x, y) < alphaThreshold { any = true; break }
            if any { top = min(top, y); bottom = max(bottom, y + 1) }
        }
        windows.append(Rect(x: x0, y: top, w: x1 - x0, h: bottom - top))
    }
}

if windows.count != cuts {
    for (idx, r) in windows.enumerated() {
        print("WINDOW:\(idx + 1)|X:\(r.x)|Y:\(r.y)|W:\(r.w)|H:\(r.h)")
    }
    print("DETECT:none|reason=found=\(windows.count)|expected=\(cuts)")
    exit(0)
}

// 行優先の並び (行バンド順 -> 列バンド順) は上の走査順のまま
for (idx, r) in windows.enumerated() {
    print("WINDOW:\(idx + 1)|X:\(r.x)|Y:\(r.y)|W:\(r.w)|H:\(r.h)")
}

let rows = rowsFound
let cols = windows.count / max(1, rows)
let widths = windows.map { $0.w }, heights = windows.map { $0.h }
let tolerance = 2
var uniform = (widths.max()! - widths.min()! <= tolerance) && (heights.max()! - heights.min()! <= tolerance)
    && (rows * cols == windows.count)
// 隙間 (縦: 行バンド間、横: 同じ行の隣接窓)
var vGaps: [Int] = []
if rows > 1 {
    for r in 1..<rows {
        let prev = windows[(r - 1) * cols], cur = windows[r * cols]
        vGaps.append(cur.y - (prev.y + prev.h))
    }
}
var hGaps: [Int] = []
if cols > 1 {
    for r in 0..<rows {
        for c in 1..<cols {
            let prev = windows[r * cols + c - 1], cur = windows[r * cols + c]
            hGaps.append(cur.x - (prev.x + prev.w))
        }
    }
}
if let mx = vGaps.max(), let mn = vGaps.min(), mx - mn > tolerance { uniform = false }
if let mx = hGaps.max(), let mn = hGaps.min(), mx - mn > tolerance { uniform = false }
print("GRID:rows=\(rows)|cols=\(cols)|uniform=\(uniform ? "yes" : "no")")

// CELL: 同じ行の窓は y 範囲を、同じ列の窓は x 範囲をそれぞれ和集合に揃え (装飾が窓の縁に
// 食い込んで実測が欠けていても格子に戻す)、bleed 分だけ外側に広げる (画像の外にははみ出さない)。
// フレームは写真の上に重なるので、窓より大きいセルは不透明部分に隠れて害がない。
var rowY: [Int: (Int, Int)] = [:], colX: [Int: (Int, Int)] = [:]
for (idx, r) in windows.enumerated() {
    let ry = rowY[windowRow[idx]] ?? (r.y, r.y + r.h)
    rowY[windowRow[idx]] = (min(ry.0, r.y), max(ry.1, r.y + r.h))
    let cx = colX[windowCol[idx]] ?? (r.x, r.x + r.w)
    colX[windowCol[idx]] = (min(cx.0, r.x), max(cx.1, r.x + r.w))
}
var partial = false
for (idx, r) in windows.enumerated() {
    let (y0, y1) = rowY[windowRow[idx]]!, (x0, x1) = colX[windowCol[idx]]!
    if (x1 - x0) - r.w > tolerance || (y1 - y0) - r.h > tolerance { partial = true }
    let x = max(0, x0 - bleed), y = max(0, y0 - bleed)
    let xe = min(width, x1 + bleed), ye = min(height, y1 + bleed)
    print("CELL:\(idx + 1)|X:\(x)|Y:\(y)|W:\(xe - x)|H:\(ye - y)")
}
print("CELLS:regularized=\(partial ? "yes" : "no")|note=\(partial ? "some windows are partly covered by decorations; cells use the grid extent" : "cells equal windows plus bleed")")

// LAYOUT: 縦 1 列のときだけ (MSComposerFourCut の既存経路の定数)
if rows == cuts && cols == 1 {
    let minX = windows.map { $0.x }.min()!, maxX = windows.map { $0.x + $0.w }.max()!
    let minY = windows.first!.y, maxY = windows.last!.y + windows.last!.h
    let drawableW = (maxX - minX) + bleed * 2
    var drawableH = (maxY - minY) + bleed * 2
    let offsetY = minY - bleed
    let gapAvg = vGaps.isEmpty ? 0 : Int((Double(vGaps.reduce(0, +)) / Double(vGaps.count)).rounded())
    let marginY = max(0, gapAvg - bleed * 2)
    var adjusted = false
    while (drawableH - (cuts - 1) * marginY) % cuts != 0 {
        drawableH += 1; adjusted = true
        if drawableH + offsetY > height + 3 { break }
    }
    let cellH = (drawableH - (cuts - 1) * marginY) / cuts
    let centerX = Double(minX + maxX) / 2.0
    let centered = abs(centerX - Double(width) / 2.0) <= 1.0
    print("LAYOUT:drawable=\(drawableW)x\(drawableH)|offsetY=\(offsetY)|marginY=\(marginY)|cell=\(drawableW)x\(cellH)|centered=\(centered ? "yes" : "no")|adjusted=\(adjusted ? "yes" : "no")")
}
