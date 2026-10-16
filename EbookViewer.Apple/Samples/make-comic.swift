// 同梱サンプルの CBZ を作る。絵は図形とテキストだけで描いた自作なので、権利関係の問題はない。
//
//     swift make-comic.swift [出力先.cbz]
//
// 既定の出力先は ../App/EbookViewer/Samples/sample-comic.cbz (アプリのバンドルに入る)。
// 右開き (Manga="YES")、表紙の単独表示、見開きページ (DoublePage) の確認に使う。

import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// MARK: - 描画のための小道具

let pageWidth = 1200.0
let pageHeight = 1700.0

let ink = CGColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 1)
let paper = CGColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1)
let accent = CGColor(red: 0.84, green: 0.33, blue: 0.27, alpha: 1)
let sky = CGColor(red: 0.80, green: 0.87, blue: 0.91, alpha: 1)
let shade = CGColor(red: 0.90, green: 0.89, blue: 0.86, alpha: 1)

func makeContext(width: Double, height: Double) -> CGContext {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                        bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(paper)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx
}

func font(_ size: Double, bold: Bool = false) -> CTFont {
    let name = bold ? "HiraginoSans-W6" : "HiraginoSans-W3"
    return CTFontCreateWithName(name as CFString, size, nil)
}

enum Align { case left, center, right }

/// 1 行のテキストを描く。y は文字の下端。
func draw(_ text: String, in ctx: CGContext, at point: CGPoint, size: Double,
          bold: Bool = false, align: Align = .center, color: CGColor? = nil) {
    let attrs: [CFString: Any] = [
        kCTFontAttributeName: font(size, bold: bold),
        kCTForegroundColorAttributeName: color ?? ink,
    ]
    let string = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
    let line = CTLineCreateWithAttributedString(string)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    var x = point.x
    switch align {
    case .left: break
    case .center: x -= width / 2
    case .right: x -= width
    }
    ctx.textPosition = CGPoint(x: x, y: point.y)
    CTLineDraw(line, ctx)
}

/// 縦に並べた複数行。
func draw(lines: [String], in ctx: CGContext, at point: CGPoint, size: Double,
          leading: Double = 1.5, bold: Bool = false, align: Align = .center) {
    for (i, line) in lines.enumerated() {
        draw(line, in: ctx, at: CGPoint(x: point.x, y: point.y - Double(i) * size * leading),
             size: size, bold: bold, align: align)
    }
}

/// コマ枠。
func panel(_ rect: CGRect, in ctx: CGContext, fill: CGColor? = nil) {
    if let fill {
        ctx.setFillColor(fill)
        ctx.fill(rect)
    }
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(6)
    ctx.stroke(rect)
}

/// 吹き出し (楕円 + しっぽ)。
func balloon(center: CGPoint, size: CGSize, tail: CGPoint, in ctx: CGContext) {
    let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                      width: size.width, height: size.height)
    ctx.setFillColor(paper)
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(4)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: center.x - 30, y: rect.minY + 10))
    ctx.addLine(to: tail)
    ctx.addLine(to: CGPoint(x: center.x + 30, y: rect.minY + 10))
    ctx.closePath()
    ctx.drawPath(using: .fillStroke)
    ctx.addEllipse(in: rect)
    ctx.drawPath(using: .fillStroke)
}

/// 主人公 (丸と三角だけの猫)。向きは facing (1 で右向き)。
func cat(at point: CGPoint, scale: Double, in ctx: CGContext, facing: Double = 1, happy: Bool = false) {
    let r = 70.0 * scale
    // 体
    ctx.setFillColor(shade)
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(5)
    let body = CGRect(x: point.x - r * 0.9, y: point.y - r * 1.9, width: r * 1.8, height: r * 1.6)
    ctx.beginPath()
    ctx.addEllipse(in: body)
    ctx.drawPath(using: .fillStroke)
    // しっぽ
    ctx.beginPath()
    ctx.move(to: CGPoint(x: point.x - facing * r * 0.85, y: point.y - r * 1.1))
    ctx.addCurve(to: CGPoint(x: point.x - facing * r * 1.9, y: point.y - r * 0.2),
                 control1: CGPoint(x: point.x - facing * r * 1.6, y: point.y - r * 1.5),
                 control2: CGPoint(x: point.x - facing * r * 2.0, y: point.y - r * 1.0))
    ctx.strokePath()
    // 耳
    ctx.beginPath()
    for dx in [-0.55, 0.55] {
        ctx.move(to: CGPoint(x: point.x + r * dx - r * 0.25, y: point.y + r * 0.55))
        ctx.addLine(to: CGPoint(x: point.x + r * dx, y: point.y + r * 1.15))
        ctx.addLine(to: CGPoint(x: point.x + r * dx + r * 0.25, y: point.y + r * 0.55))
        ctx.closePath()
    }
    ctx.setFillColor(shade)
    ctx.drawPath(using: .fillStroke)
    // 頭
    ctx.beginPath()
    ctx.addEllipse(in: CGRect(x: point.x - r, y: point.y - r * 0.85, width: r * 2, height: r * 1.7))
    ctx.drawPath(using: .fillStroke)
    // 目と口
    ctx.setFillColor(ink)
    for dx in [-0.38, 0.38] {
        if happy {
            ctx.setStrokeColor(ink)
            ctx.setLineWidth(6)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: point.x + r * dx - r * 0.16, y: point.y + r * 0.18))
            ctx.addCurve(to: CGPoint(x: point.x + r * dx + r * 0.16, y: point.y + r * 0.18),
                         control1: CGPoint(x: point.x + r * dx - r * 0.06, y: point.y + r * 0.36),
                         control2: CGPoint(x: point.x + r * dx + r * 0.06, y: point.y + r * 0.36))
            ctx.strokePath()
        } else {
            ctx.fillEllipse(in: CGRect(x: point.x + r * dx - r * 0.1, y: point.y + r * 0.12,
                                       width: r * 0.2, height: r * 0.26))
        }
    }
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(4)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: point.x, y: point.y - r * 0.05))
    ctx.addLine(to: CGPoint(x: point.x, y: point.y - r * 0.2))
    ctx.strokePath()
    ctx.beginPath()
    ctx.addArc(center: CGPoint(x: point.x - r * 0.16, y: point.y - r * 0.2), radius: r * 0.16,
               startAngle: .pi, endAngle: 0, clockwise: true)
    ctx.strokePath()
    ctx.beginPath()
    ctx.addArc(center: CGPoint(x: point.x + r * 0.16, y: point.y - r * 0.2), radius: r * 0.16,
               startAngle: .pi, endAngle: 0, clockwise: true)
    ctx.strokePath()
}

/// 開いた本 (ページの線まで入れた簡単な形)。
func book(at point: CGPoint, scale: Double, in ctx: CGContext, open: Bool = true) {
    let w = 150.0 * scale
    let h = 110.0 * scale
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(5)
    if open {
        ctx.setFillColor(paper)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: point.x - w, y: point.y))
        ctx.addQuadCurve(to: CGPoint(x: point.x, y: point.y + h * 0.15),
                         control: CGPoint(x: point.x - w * 0.5, y: point.y + h * 0.3))
        ctx.addQuadCurve(to: CGPoint(x: point.x + w, y: point.y),
                         control: CGPoint(x: point.x + w * 0.5, y: point.y + h * 0.3))
        ctx.addLine(to: CGPoint(x: point.x + w, y: point.y - h))
        ctx.addQuadCurve(to: CGPoint(x: point.x, y: point.y - h * 0.85),
                         control: CGPoint(x: point.x + w * 0.5, y: point.y - h * 0.7))
        ctx.addQuadCurve(to: CGPoint(x: point.x - w, y: point.y - h),
                         control: CGPoint(x: point.x - w * 0.5, y: point.y - h * 0.7))
        ctx.closePath()
        ctx.drawPath(using: .fillStroke)
        ctx.setLineWidth(3)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: point.x, y: point.y + h * 0.15))
        ctx.addLine(to: CGPoint(x: point.x, y: point.y - h * 0.85))
        ctx.strokePath()
        // ページの罫線 (縦書きらしく縦の線を入れる)
        ctx.setLineWidth(2)
        for i in 1...4 {
            let dx = Double(i) * w * 0.17
            for sign in [-1.0, 1.0] {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: point.x + sign * dx, y: point.y - h * 0.15))
                ctx.addLine(to: CGPoint(x: point.x + sign * dx, y: point.y - h * 0.7))
                ctx.strokePath()
            }
        }
    } else {
        ctx.setFillColor(accent)
        let rect = CGRect(x: point.x - w * 0.6, y: point.y - h, width: w * 1.2, height: h * 1.1)
        ctx.beginPath()
        ctx.addRect(rect)
        ctx.drawPath(using: .fillStroke)
        ctx.setFillColor(paper)
        ctx.fill(CGRect(x: rect.minX + 14, y: rect.minY + 10, width: 10, height: rect.height - 20))
    }
}

/// ページ番号の丸い札。
func pageBadge(_ number: Int, in ctx: CGContext, width: Double, onRight: Bool) {
    let r = 38.0
    let x = onRight ? width - 70 : 70.0
    let y = 70.0
    ctx.setFillColor(ink)
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    draw("\(number)", in: ctx, at: CGPoint(x: x, y: y - 16), size: 44, bold: true,
         align: .center, color: paper)
}

// MARK: - ページ

func coverPage() -> CGContext {
    let ctx = makeContext(width: pageWidth, height: pageHeight)
    ctx.setFillColor(sky)
    ctx.fill(CGRect(x: 60, y: 60, width: pageWidth - 120, height: pageHeight - 120))
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(8)
    ctx.stroke(CGRect(x: 60, y: 60, width: pageWidth - 120, height: pageHeight - 120))
    draw("サンプルコミック", in: ctx, at: CGPoint(x: pageWidth / 2, y: pageHeight - 330), size: 96, bold: true)
    draw("EbookViewer", in: ctx, at: CGPoint(x: pageWidth / 2, y: pageHeight - 430), size: 48,
         color: accent)
    cat(at: CGPoint(x: pageWidth / 2, y: 700), scale: 2.6, in: ctx, happy: true)
    book(at: CGPoint(x: pageWidth / 2, y: 520), scale: 1.6, in: ctx, open: false)
    draw(lines: ["右開き (右から左へ) のサンプルです", "全 6 ページ"],
         in: ctx, at: CGPoint(x: pageWidth / 2, y: 260), size: 40)
    return ctx
}

/// 3 コマのページ。
func storyPage(number: Int, top: String, left: String, right: String, scene: Int) -> CGContext {
    let ctx = makeContext(width: pageWidth, height: pageHeight)
    let margin = 70.0
    let gap = 30.0
    let topRect = CGRect(x: margin, y: pageHeight * 0.52, width: pageWidth - margin * 2,
                         height: pageHeight * 0.52 - margin)
    let halfWidth = (pageWidth - margin * 2 - gap) / 2
    let bottomHeight = pageHeight * 0.52 - margin - gap - 60
    let leftRect = CGRect(x: margin, y: margin + 60, width: halfWidth, height: bottomHeight)
    let rightRect = CGRect(x: margin + halfWidth + gap, y: margin + 60,
                           width: halfWidth, height: bottomHeight)

    panel(topRect, in: ctx, fill: sky)
    panel(rightRect, in: ctx, fill: nil)
    panel(leftRect, in: ctx, fill: shade)

    // 上のコマ
    ctx.saveGState()
    ctx.clip(to: topRect)
    switch scene {
    case 1:
        cat(at: CGPoint(x: topRect.midX - 120, y: topRect.minY + 150), scale: 1.8, in: ctx)
        book(at: CGPoint(x: topRect.midX + 180, y: topRect.minY + 170), scale: 1.1, in: ctx, open: false)
    case 2:
        cat(at: CGPoint(x: topRect.midX, y: topRect.minY + 170), scale: 2.0, in: ctx, happy: true)
        book(at: CGPoint(x: topRect.midX, y: topRect.minY + 120), scale: 1.3, in: ctx)
    default:
        cat(at: CGPoint(x: topRect.midX + 150, y: topRect.minY + 150), scale: 1.7, in: ctx, facing: -1)
        book(at: CGPoint(x: topRect.midX - 150, y: topRect.minY + 160), scale: 1.2, in: ctx)
    }
    balloon(center: CGPoint(x: topRect.midX, y: topRect.maxY - 130), size: CGSize(width: 620, height: 170),
            tail: CGPoint(x: topRect.midX - 80, y: topRect.maxY - 260), in: ctx)
    draw(top, in: ctx, at: CGPoint(x: topRect.midX, y: topRect.maxY - 150), size: 46, bold: true)
    ctx.restoreGState()

    // 下の 2 コマ。右開きなので右のコマが先
    ctx.saveGState()
    ctx.clip(to: rightRect)
    cat(at: CGPoint(x: rightRect.midX, y: rightRect.minY + 130), scale: 1.4, in: ctx, happy: scene == 2)
    draw(right, in: ctx, at: CGPoint(x: rightRect.midX, y: rightRect.maxY - 90), size: 40)
    ctx.restoreGState()

    ctx.saveGState()
    ctx.clip(to: leftRect)
    book(at: CGPoint(x: leftRect.midX, y: leftRect.minY + 230), scale: 1.2, in: ctx)
    draw(left, in: ctx, at: CGPoint(x: leftRect.midX, y: leftRect.maxY - 90), size: 40)
    ctx.restoreGState()

    pageBadge(number, in: ctx, width: pageWidth, onRight: number % 2 == 0)
    return ctx
}

/// 横長の見開きページ (ComicInfo で DoublePage にする)。
func spreadPage(number: Int) -> CGContext {
    let width = pageWidth * 2
    let ctx = makeContext(width: width, height: pageHeight)
    panel(CGRect(x: 70, y: 70, width: width - 140, height: pageHeight - 140), in: ctx, fill: sky)
    draw("おしまい", in: ctx, at: CGPoint(x: width / 2, y: pageHeight - 420), size: 130, bold: true)
    cat(at: CGPoint(x: width / 2 - 560, y: 620), scale: 2.2, in: ctx, happy: true)
    cat(at: CGPoint(x: width / 2 + 560, y: 620), scale: 2.2, in: ctx, facing: -1, happy: true)
    book(at: CGPoint(x: width / 2, y: 660), scale: 1.8, in: ctx)
    draw(lines: ["横長のページは 1 枚で表示されます (ComicInfo の DoublePage)",
                 "見開き・単ページ・縦スクロールはツールバーから切り替えられます"],
         in: ctx, at: CGPoint(x: width / 2, y: 300), size: 44)
    pageBadge(number, in: ctx, width: width, onRight: false)
    return ctx
}

// MARK: - 書き出し

func writePng(_ ctx: CGContext, to url: URL) throws {
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw NSError(domain: "make-comic", code: 1) }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw NSError(domain: "make-comic", code: 2) }
}

let comicInfo = """
<?xml version="1.0" encoding="utf-8"?>
<ComicInfo xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <Title>サンプルコミック</Title>
  <Series>EbookViewer サンプル</Series>
  <Summary>EbookViewer に同梱しているサンプルのコミックです。右開き (右から左へ)、表紙の単独表示、見開きページの表示を確かめられます。絵は図形で描いた自作のもので、第三者の著作物は含みません。</Summary>
  <Writer>EbookViewer</Writer>
  <Publisher>sanpu-ya</Publisher>
  <LanguageISO>ja</LanguageISO>
  <Manga>YesAndRightToLeft</Manga>
  <PageCount>6</PageCount>
  <Pages>
    <Page Image="0" Type="FrontCover" ImageWidth="1200" ImageHeight="1700" Bookmark="表紙" />
    <Page Image="1" ImageWidth="1200" ImageHeight="1700" Bookmark="はじまり" />
    <Page Image="2" ImageWidth="1200" ImageHeight="1700" />
    <Page Image="3" ImageWidth="1200" ImageHeight="1700" />
    <Page Image="4" ImageWidth="1200" ImageHeight="1700" />
    <Page Image="5" DoublePage="true" ImageWidth="2400" ImageHeight="1700" Bookmark="見開き" />
  </Pages>
</ComicInfo>

"""

let fm = FileManager.default
let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let defaultOut = scriptDir.deletingLastPathComponent()
    .appendingPathComponent("App/EbookViewer/Samples/sample-comic.cbz")
let out = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : defaultOut

let work = fm.temporaryDirectory.appendingPathComponent("ebookviewer-sample-comic-\(UUID().uuidString)")
try fm.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: work) }

let pages: [CGContext] = [
    coverPage(),
    storyPage(number: 2, top: "本を見つけた。", left: "ひらいてみる。", right: "なんだろう？", scene: 1),
    storyPage(number: 3, top: "縦書きだ。", left: "ルビもある。", right: "読めるぞ。", scene: 2),
    storyPage(number: 4, top: "ページは右から左へ。", left: "画面の端をタップ。", right: "スワイプでもいい。", scene: 3),
    storyPage(number: 5, top: "読んだところは覚えている。", left: "次に開くと続きから。", right: "もう一冊。", scene: 1),
    spreadPage(number: 6),
]

for (i, ctx) in pages.enumerated() {
    try writePng(ctx, to: work.appendingPathComponent(String(format: "page-%02d.png", i + 1)))
}
try comicInfo.write(to: work.appendingPathComponent("ComicInfo.xml"), atomically: true, encoding: .utf8)

try? fm.removeItem(at: out)
try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
let zip = Process()
zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
zip.currentDirectoryURL = work
zip.arguments = ["-q", "-X", out.path] + (try fm.contentsOfDirectory(atPath: work.path).sorted())
try zip.run()
zip.waitUntilExit()
guard zip.terminationStatus == 0 else { exit(zip.terminationStatus) }

let size = (try fm.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
print("\(out.path) (\(size) バイト)")
