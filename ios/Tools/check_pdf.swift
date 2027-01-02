import CoreText
import Foundation
import PDFKit

// Test-only. The app does not control how other applications serialize fonts.
// Only the fixed BMP samples and approved Kitab fonts from check_pdf.py are used.
enum Issue: Error { case input, font, export, page, width, missingGlyph }

private let size: CGFloat = 36

/// An alternative for hosts that control their PDF writer. The vector drawing
/// uses the shaped runs. Its selectable layer uses only input characters, in
/// visual run order. No generated mark enters the backing Unicode string.
private func drawProof(_ text: String, _ line: CTLine, _ width: CGFloat, _ origin: CGPoint,
                       _ font: CTFont, _ graphics: CGFont, _ pdf: CGContext) throws {
    guard text.unicodeScalars.allSatisfy({ $0.value <= 0xFFFF }) else { throw Issue.input }
    var raw = [UniChar]()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let count = CTRunGetGlyphCount(run)
        var ids = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: count), &ids)
        CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        guard CTFontCopyPostScriptName(runFont) as String == CTFontCopyPostScriptName(font) as String,
              !ids.contains(0) else { throw Issue.missingGlyph }
        for j in ids.indices {
            var offset = CGAffineTransform(translationX: origin.x + positions[j].x, y: origin.y + positions[j].y)
            if let path = CTFontCreatePathForGlyph(runFont, ids[j], &offset) {
                pdf.addPath(path)
                pdf.fillPath()
            }
        }
        let r = CTRunGetStringRange(run)
        let part = (text as NSString).substring(with: NSRange(location: r.location, length: r.length))
        raw += CTRunGetStatus(run).contains(.rightToLeft) ? Array(part.utf16.reversed()) : Array(part.utf16)
    }
    var glyphs = [CGGlyph](repeating: 0, count: raw.count)
    guard raw.count == text.utf16.count, CTFontGetGlyphsForCharacters(font, raw, &glyphs, raw.count)
    else { throw Issue.missingGlyph }
    var advances = [CGSize](repeating: .zero, count: raw.count)
    var total = CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
    // Readers infer word boundaries from geometry. Give real spaces a
    // selectable gap, keeping the source line within the visible line bounds.
    for i in raw.indices where raw[i] == 32 {
        let extra = size * 2 / 9
        total += extra
        advances[i].width += extra
    }
    guard total > 0 else { throw Issue.width }
    pdf.translateBy(x: origin.x, y: origin.y)
    pdf.scaleBy(x: width / total, y: 1)
    var point = CGPoint.zero
    var offsets = [CGPoint]()
    for advance in advances {
        offsets.append(point)
        point.x += advance.width
    }
    pdf.setTextDrawingMode(.invisible)
    pdf.setFont(graphics)
    pdf.setFontSize(size)
    pdf.showGlyphs(glyphs, at: offsets)
}

private func export(_ face: URL, _ url: URL, _ lines: [String], sourceLayer: Bool) throws {
    guard let provider = CGDataProvider(url: face as CFURL), let graphics = CGFont(provider)
    else { throw Issue.font }
    let font = CTFontCreateWithGraphicsFont(graphics, size, nil, nil)
    var bounds = CGRect(x: 0, y: 0, width: 720, height: 120)
    guard !FileManager.default.fileExists(atPath: url.path),
          let pdf = CGContext(url as CFURL, mediaBox: &bounds, nil) else { throw Issue.export }
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTLanguageAttributeName as String): "ar"
    ]
    for text in lines {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        guard width > 0 && width < 672 else { throw Issue.width }
        pdf.beginPDFPage(nil)
        pdf.setFillColor(gray: 0, alpha: 1)
        pdf.textMatrix = .identity
        let origin = CGPoint(x: (720 - width) / 2, y: 45)
        if sourceLayer {
            try drawProof(text, line, width, origin, font, graphics, pdf)
        } else {
            pdf.textPosition = origin
            CTLineDraw(line, pdf)
        }
        pdf.endPDFPage()
    }
    pdf.closePDF()
    guard let doc = PDFDocument(url: url), doc.pageCount == lines.count else { throw Issue.page }
    let results = lines.indices.map { doc.page(at: $0)?.string ?? "" }
    FileHandle.standardOutput.write(try JSONEncoder().encode(results))
}

let args = CommandLine.arguments
guard args.count == 4, ["native", "source"].contains(args[3]) else { throw Issue.input }
let samples = try JSONDecoder().decode([String].self, from: FileHandle.standardInput.readDataToEndOfFile())
guard !samples.isEmpty, samples.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 256 }) else { throw Issue.input }
try export(URL(fileURLWithPath: args[1]), URL(fileURLWithPath: args[2]), samples, sourceLayer: args[3] == "source")
