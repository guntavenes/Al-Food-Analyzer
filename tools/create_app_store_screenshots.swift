import AppKit

let canvasW = 1206
let canvasH = 2622
let outputDir = URL(fileURLWithPath: "/Users/enesguntav/Dev/AI Food Analyzer/assets/app_store/tr")
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

struct Slide {
    let file: String
    let title: String
    let subtitle: String
    let label: String
    let cropTop: CGFloat
    let cropBottom: CGFloat

    init(file: String, title: String, subtitle: String, label: String, cropTop: CGFloat = 0, cropBottom: CGFloat = 0) {
        self.file = file
        self.title = title
        self.subtitle = subtitle
        self.label = label
        self.cropTop = cropTop
        self.cropBottom = cropBottom
    }
}

let desktop = "/Users/enesguntav/Desktop/"
let slides = [
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.20.42.png",
          title: "Beslenmeni akıllı\nbir asistanla yönet",
          subtitle: "Analiz, takip ve hedeflerin tek bir yerde.",
          label: "GÜNLÜK BESLENME ASİSTANI", cropTop: 590),
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.03.48.png",
          title: "Fotoğrafını çek,\nöğününü analiz et",
          subtitle: "Yapay zekâ kalori ve besin değerlerini saniyeler içinde tahmin etsin.",
          label: "YAPAY ZEKÂ DESTEKLİ ANALİZ"),
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.04.06.png",
          title: "Kalori ve makroları\nayrıntılı gör",
          subtitle: "Porsiyon, protein, karbonhidrat ve daha fazlası.",
          label: "DETAYLI BESİN ANALİZİ", cropBottom: 455),
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.04.24.png",
          title: "Daha dengeli seçimler\niçin öneriler al",
          subtitle: "Sağlık puanı, içerik riskleri ve daha sağlıklı dokunuşlar.",
          label: "PREMİUM İÇGÖRÜLER", cropBottom: 430),
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.03.39.png",
          title: "İstediğin yöntemle\nhızla tara",
          subtitle: "Kamera, galeri veya barkod ile öğününü kolayca ekle.",
          label: "ESNEK TARAMA"),
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.20.36.png",
          title: "Günlük özetin\nher zaman yanında",
          subtitle: "Kalori ve makrolarını son 7 günle birlikte takip et.",
          label: "BESLENME ÖZETİ"),
    Slide(file: desktop + "Screenshot iPhone 17 Pro 31.10.2026 at 18.20.53.png",
          title: "Hedeflerini kendine\ngöre belirle",
          subtitle: "Kalori ve protein hedeflerini kişiselleştir.",
          label: "KİŞİSEL HEDEFLER"),
]

let regular = NSFont(name: "SF Pro Display", size: 36) ?? NSFont.systemFont(ofSize: 36)
let bold = NSFont(name: "SF Pro Display", size: 78) ?? NSFont.boldSystemFont(ofSize: 78)
let smallBold = NSFont(name: "SF Pro Display", size: 23) ?? NSFont.boldSystemFont(ofSize: 23)
let dark = NSColor(calibratedRed: 0.045, green: 0.085, blue: 0.068, alpha: 1)
let green = NSColor(calibratedRed: 0.02, green: 0.47, blue: 0.34, alpha: 1)
let cream = NSColor(calibratedRed: 0.976, green: 0.966, blue: 0.925, alpha: 1)
let gold = NSColor(calibratedRed: 0.90, green: 0.73, blue: 0.34, alpha: 1)

func roundedPath(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawText(_ text: String, rect: CGRect, font: NSFont, color: NSColor, lineHeight: CGFloat? = nil) {
    let style = NSMutableParagraphStyle()
    style.alignment = .left
    style.lineBreakMode = .byWordWrapping
    if let lineHeight { style.minimumLineHeight = lineHeight; style.maximumLineHeight = lineHeight }
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
    NSAttributedString(string: text, attributes: attrs).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
}

func makeSlide(_ slide: Slide, index: Int) throws -> URL {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: canvasW, pixelsHigh: canvasH,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else { throw NSError(domain: "render", code: 1) }
    rep.size = NSSize(width: canvasW, height: canvasH)
    guard let base = NSGraphicsContext(bitmapImageRep: rep) else { throw NSError(domain: "render", code: 2) }
    NSGraphicsContext.current = base
    let ctx = base.cgContext
    func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: CGFloat(canvasH) - y - h, width: w, height: h)
    }

    ctx.setFillColor(cream.cgColor); ctx.fill(R(0, 0, CGFloat(canvasW), CGFloat(canvasH)))
    ctx.setFillColor(NSColor(calibratedRed: 0.88, green: 0.95, blue: 0.90, alpha: 1).cgColor)
    ctx.fillEllipse(in: R(-250, 1960, 820, 820))
    ctx.setFillColor(NSColor(calibratedRed: 0.98, green: 0.93, blue: 0.78, alpha: 1).cgColor)
    ctx.fillEllipse(in: R(830, -210, 600, 600))

    // Brand line
    ctx.setFillColor(green.cgColor)
    ctx.addPath(roundedPath(R(72, 66, 48, 48), 14)); ctx.fillPath()
    drawText("✦", rect: R(84, 70, 30, 30), font: NSFont.boldSystemFont(ofSize: 21), color: .white)
    drawText("AI FOOD ANALYZER", rect: R(138, 72, 520, 40), font: smallBold, color: green)
    drawText(String(format: "%02d", index + 1), rect: R(1060, 72, 80, 40), font: smallBold, color: dark.withAlphaComponent(0.45))

    drawText(slide.title, rect: R(72, 150, 1060, 205), font: bold, color: dark, lineHeight: 84)
    drawText(slide.subtitle, rect: R(75, 368, 1035, 105), font: regular, color: dark.withAlphaComponent(0.68), lineHeight: 46)

    // Feature label
    ctx.setFillColor(gold.withAlphaComponent(0.20).cgColor)
    ctx.addPath(roundedPath(R(72, 490, 455, 60), 30)); ctx.fillPath()
    drawText(slide.label, rect: R(100, 505, 410, 35), font: smallBold, color: dark)

    guard let source = NSImage(contentsOfFile: slide.file), let sourceCG = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        throw NSError(domain: "image", code: 3, userInfo: [NSLocalizedDescriptionKey: slide.file])
    }
    var cg = sourceCG
    if slide.cropTop > 0 || slide.cropBottom > 0 {
        let top = Int(slide.cropTop)
        let bottom = Int(slide.cropBottom)
        let h = sourceCG.height - top - bottom
        if let cropped = sourceCG.cropping(to: CGRect(x: 0, y: top, width: sourceCG.width, height: h)) { cg = cropped }
    }
    let naturalHeight = CGFloat(cg.height) * 942 / CGFloat(cg.width) + 20
    let frameHeight = min(2110, naturalHeight)
    let frame = R(122, 610, 962, frameHeight)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 26), blur: 38, color: NSColor.black.withAlphaComponent(0.20).cgColor)
    ctx.setFillColor(NSColor.white.cgColor); ctx.addPath(roundedPath(frame, 74)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(roundedPath(frame.insetBy(dx: 10, dy: 10), 64)); ctx.clip()
    let drawRect = frame.insetBy(dx: 10, dy: 10)
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: drawRect)
    ctx.restoreGState()
    ctx.setStrokeColor(dark.withAlphaComponent(0.12).cgColor); ctx.setLineWidth(3)
    ctx.addPath(roundedPath(frame, 74)); ctx.strokePath()

    let url = outputDir.appendingPathComponent(String(format: "%02d-%@.png", index + 1, ["assistant", "photo-analysis", "nutrition-detail", "smart-suggestions", "scan-options", "weekly-summary", "personal-goals"][index]))
    guard let data = rep.representation(using: .png, properties: [:]) else { throw NSError(domain: "png", code: 4) }
    try data.write(to: url)
    return url
}

var outputs: [URL] = []
for (index, slide) in slides.enumerated() { outputs.append(try makeSlide(slide, index: index)) }

// Contact sheet for quick visual QA.
let thumbW = 302, thumbH = 656, gap = 24
let sheetW = thumbW * 4 + gap * 5, sheetH = thumbH * 2 + gap * 3
guard let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: sheetW, pixelsHigh: sheetH,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let sheetBase = NSGraphicsContext(bitmapImageRep: sheet) else { exit(2) }
NSGraphicsContext.current = sheetBase
let sheetCtx = sheetBase.cgContext
func SR(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: CGFloat(sheetH) - y - h, width: w, height: h)
}
sheetCtx.setFillColor(NSColor(calibratedWhite: 0.11, alpha: 1).cgColor); sheetCtx.fill(SR(0, 0, CGFloat(sheetW), CGFloat(sheetH)))
for (i, url) in outputs.enumerated() {
    guard let image = NSImage(contentsOf: url), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let col = i % 4, row = i / 4
    let rect = SR(CGFloat(gap + col * (thumbW + gap)), CGFloat(gap + row * (thumbH + gap)), CGFloat(thumbW), CGFloat(thumbH))
    sheetCtx.draw(cg, in: rect)
}
let previewURL = outputDir.appendingPathComponent("preview-contact-sheet.png")
try sheet.representation(using: .png, properties: [:])!.write(to: previewURL)
print(outputs.map(\.path).joined(separator: "\n"))
print(previewURL.path)
