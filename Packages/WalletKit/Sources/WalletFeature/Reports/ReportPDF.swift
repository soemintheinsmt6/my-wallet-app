import CoreGraphics
import CoreText
import Foundation
import WalletDomain

/// Native paginated PDF generation works on iOS and macOS without a network service.
///
/// The report is laid out twice: once without a context to count the pages, so every footer can
/// say "Page 2 of 5", then again to draw. A4 pages with 48-point side margins; page 1 opens with
/// a colored band, later pages with a slim running header.
enum ReportPDF {
    static func data(for report: FinancialReport, generated: Date = Date()) throws -> Data {
        let pageCount = ReportLayout(report: report, generated: generated, context: nil, pageCount: 0).run()
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output) else { throw CocoaError(.fileWriteUnknown) }
        var media = ReportLayout.page
        let info = [kCGPDFContextTitle: "\(report.title) · \(report.subtitle)", kCGPDFContextCreator: "My Wallet"] as CFDictionary
        guard let context = CGContext(consumer: consumer, mediaBox: &media, info) else { throw CocoaError(.fileWriteUnknown) }
        _ = ReportLayout(report: report, generated: generated, context: context, pageCount: pageCount).run()
        context.closePDF()
        return output as Data
    }
}

/// Vivid like the app: system blue to indigo for the band, system green and red for money in and
/// out. Amounts printed as text use the increased-contrast variants so they stay legible on paper.
private enum Palette {
    static let accent = rgb(0x007AFF)
    static let accentEnd = rgb(0x5856D6)
    static let ink = rgb(0x1C1C1E)
    static let secondary = rgb(0x6C6C70)
    static let hairline = rgb(0xE3E3E8)
    static let track = rgb(0xEDEDF2)
    static let white = rgb(0xFFFFFF)
    static let uncategorized = rgb(0xAEAEB2)

    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func white(_ alpha: CGFloat) -> CGColor { rgb(0xFFFFFF, alpha: alpha) }

    static func text(_ tone: FinancialReport.Tone) -> CGColor {
        switch tone {
        case .neutral: ink
        case .positive: rgb(0x248A3D)
        case .negative: rgb(0xD70015)
        }
    }

    static func mark(_ tone: FinancialReport.Tone) -> CGColor {
        switch tone {
        case .neutral: accent
        case .positive: rgb(0x34C759)
        case .negative: rgb(0xFF3B30)
        }
    }

    static func tint(_ tone: FinancialReport.Tone) -> CGColor {
        switch tone {
        case .neutral: rgb(0x007AFF, alpha: 0.07)
        case .positive: rgb(0x34C759, alpha: 0.11)
        case .negative: rgb(0xFF3B30, alpha: 0.09)
        }
    }

    static func category(_ color: CategoryColor?) -> CGColor { color.map { rgb($0.rawValue) } ?? uncategorized }
}

private enum Weight: CGFloat {
    case regular = 0, medium = 0.23, semibold = 0.3, bold = 0.4
}

/// Positions are measured from the top of the page and flipped only when drawing. With no
/// context it measures without drawing; both passes make the same decisions.
private final class ReportLayout {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private let margin: CGFloat = 48
    private var right: CGFloat { Self.page.width - margin }
    private var width: CGFloat { right - margin }
    private let bodyBottom: CGFloat = 780

    private let report: FinancialReport
    private let generated: Date
    private let context: CGContext?
    private let pageCount: Int
    private var pageNumber = 0
    private var pageTop: CGFloat = 0
    private var y: CGFloat = 0
    private var fonts: [String: CTFont] = [:]

    init(report: FinancialReport, generated: Date, context: CGContext?, pageCount: Int) {
        self.report = report; self.generated = generated; self.context = context; self.pageCount = pageCount
    }

    /// Lays out the whole report and returns its number of pages.
    func run() -> Int {
        newPage()
        for (index, section) in report.sections.enumerated() {
            heading(section.title, first: index == 0)
            for item in section.items {
                switch item {
                case .metrics(let metrics): self.metrics(metrics)
                case .proportions(let rows): proportions(rows)
                case .row(let row): self.row(row)
                case .paragraph(let string): paragraph(text(string, 10.5))
                case .note(let string): paragraph(text(string, 9, color: Palette.secondary))
                }
            }
        }
        context?.endPDFPage()
        return pageNumber
    }

    // MARK: - Pages

    private func newPage() {
        if pageNumber > 0 { context?.endPDFPage() }
        pageNumber += 1
        context?.beginPDFPage(nil)
        footer()
        if pageNumber == 1 { banner() } else { runningHeader() }
        pageTop = y
    }

    private func ensure(_ height: CGFloat) {
        if y + height > bodyBottom && y > pageTop { newPage() }
    }

    private func banner() {
        let height: CGFloat = 150
        if let context {
            context.saveGState()
            context.clip(to: flipped(CGRect(x: 0, y: 0, width: Self.page.width, height: height)))
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                      colors: [Palette.accent, Palette.accentEnd] as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: Self.page.height),
                                       end: CGPoint(x: Self.page.width, y: Self.page.height - height), options: [])
            context.restoreGState()
        }
        line(text("MY WALLET", 9, weight: .bold, color: Palette.white, kern: 1.8), x: margin, top: 34, maxWidth: 200)
        line(text("Generated \(generated.formatted(date: .long, time: .omitted))", 9, color: Palette.white(0.8)),
             x: right, top: 34, maxWidth: 260, alignRight: true)
        line(text(report.kind.uppercased(), 9.5, weight: .semibold, color: Palette.white(0.75), kern: 1.2),
             x: margin, top: 70, maxWidth: width)
        line(fitted(report.title, size: 26, minimum: 16, weight: .bold, color: Palette.white, width: width),
             x: margin, top: 86, maxWidth: width)
        line(text(report.subtitle, 12, color: Palette.white(0.88)), x: margin, top: 120, maxWidth: width)
        y = height + 30
    }

    private func runningHeader() {
        let brand = text("MY WALLET", 8, weight: .bold, color: Palette.accent, kern: 1.4)
        let brandWidth = measure(brand)
        line(brand, x: margin, top: 30, maxWidth: brandWidth + 1)
        let subtitle = text(report.subtitle, 8.5, color: Palette.secondary)
        let subtitleWidth = min(measure(subtitle), 200)
        line(subtitle, x: right, top: 30, maxWidth: 200, alignRight: true)
        line(text(report.title, 8.5, weight: .semibold), x: margin + brandWidth + 10, top: 30,
             maxWidth: width - brandWidth - subtitleWidth - 26)
        fill(CGRect(x: margin, y: 48, width: width, height: 0.5), Palette.hairline)
        y = 70
    }

    private func footer() {
        fill(CGRect(x: margin, y: 800, width: width, height: 0.5), Palette.hairline)
        line(text("My Wallet · \(report.kind)", 8, color: Palette.secondary), x: margin, top: 808, maxWidth: 300)
        line(text("Page \(pageNumber) of \(pageCount)", 8, color: Palette.secondary, mono: true),
             x: right, top: 808, maxWidth: 150, alignRight: true)
    }

    // MARK: - Blocks

    private func heading(_ title: String, first: Bool) {
        if !first { y += 26 }
        // Keep a heading with the start of its content.
        ensure(64)
        let string = text(title, 13.5, weight: .semibold)
        let height = lineHeight(string)
        fill(CGRect(x: margin, y: y + (height - 13) / 2, width: 3.5, height: 13), Palette.accent, radius: 1.75)
        line(string, x: margin + 11, top: y, maxWidth: width - 11)
        y += height + 12
    }

    private func metrics(_ metrics: [FinancialReport.Metric]) {
        let gap: CGFloat = 10, padding: CGFloat = 14
        var start = 0
        while start < metrics.count {
            let group = Array(metrics[start..<min(start + 3, metrics.count)])
            start += group.count
            let cardWidth = (width - gap * CGFloat(group.count - 1)) / CGFloat(group.count)
            let label = lineHeight(text("A", 8.5, weight: .semibold))
            let value = lineHeight(text("0", 19, weight: .bold, mono: true))
            let caption = group.contains { $0.caption != nil } ? 4 + lineHeight(text("A", 9)) : 0
            let height = padding + label + 7 + value + caption + padding
            ensure(height)
            for (index, metric) in group.enumerated() {
                let x = margin + CGFloat(index) * (cardWidth + gap)
                let inner = cardWidth - padding * 2
                fill(CGRect(x: x, y: y, width: cardWidth, height: height), Palette.tint(metric.tone), radius: 10)
                fill(CGRect(x: x + padding, y: y + padding + (label - 6) / 2, width: 6, height: 6),
                     Palette.mark(metric.tone), radius: 3)
                line(text(metric.label.uppercased(), 8.5, weight: .semibold, color: Palette.secondary, kern: 0.6),
                     x: x + padding + 11, top: y + padding, maxWidth: inner - 11)
                let valueTop = y + padding + label + 7
                line(fitted(metric.value, size: 19, minimum: 11, weight: .bold, color: Palette.text(metric.tone),
                            mono: true, width: inner),
                     x: x + padding, top: valueTop, maxWidth: inner)
                if let note = metric.caption {
                    line(text(note, 9, color: Palette.secondary), x: x + padding, top: valueTop + value + 4, maxWidth: inner)
                }
            }
            y += height + gap
        }
    }

    /// One stacked bar of every row's share, in category colors.
    private func proportions(_ rows: [FinancialReport.Row]) {
        let total = rows.compactMap(\.share).filter { $0 > 0 }.reduce(0, +)
        guard total > 0 else { return }
        let height: CGFloat = 12
        ensure(height + 16)
        if let context {
            context.saveGState()
            let bar = flipped(CGRect(x: margin, y: y, width: width, height: height))
            context.addPath(CGPath(roundedRect: bar, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
            context.clip()
            var x = margin
            for row in rows {
                guard let share = row.share, share > 0 else { continue }
                let segment = width * share / total
                // A white hairline separates neighbors; the last one runs to the end.
                let drawn = x + segment >= right - 0.5 ? segment : max(segment - 1.5, 0.5)
                fill(CGRect(x: x, y: y, width: drawn, height: height), Palette.category(row.color))
                x += segment
            }
            context.restoreGState()
        }
        y += height + 16
    }

    private func row(_ row: FinancialReport.Row) {
        if let share = row.share { return shareRow(row, share: share) }
        let padding: CGFloat = 8
        let textX = row.color == nil ? margin : margin + 16
        let title = text(row.title, 11, weight: .medium)
        let value = text(row.value, 11, weight: .semibold, color: Palette.text(row.tone), mono: true)
        let valueWidth = min(measure(value), width / 2)
        let first = max(lineHeight(title), lineHeight(value))
        let hasSecond = row.detail != nil || row.trailing != nil
        let second: CGFloat = 12
        ensure(padding + first + (hasSecond ? 4 + second : 0) + padding + (row.note == nil ? 0 : 16))

        let top = y + padding
        if row.color != nil {
            fill(CGRect(x: margin + 1, y: top + (first - 8) / 2, width: 8, height: 8), Palette.category(row.color), radius: 4)
        }
        line(title, x: textX, top: top, maxWidth: right - textX - valueWidth - 16)
        line(value, x: right, top: top, maxWidth: valueWidth, alignRight: true)
        y = top + first

        if hasSecond {
            let secondTop = y + 4
            var trailingWidth: CGFloat = 0
            if let trailing = row.trailing {
                let string = text(trailing, 9, color: Palette.secondary, mono: true)
                trailingWidth = min(measure(string), 200)
                line(string, x: right, top: secondTop, maxWidth: 200, alignRight: true)
            }
            if let detail = row.detail {
                line(text(detail, 9, color: Palette.secondary), x: textX, top: secondTop,
                     maxWidth: right - textX - trailingWidth - 16)
            }
            y = secondTop + second
        }
        if let note = row.note, !note.isEmpty {
            y += 4
            flow(text(note, 9.5, color: Palette.secondary), x: textX, width: right - textX)
        }
        y += padding
        fill(CGRect(x: textX, y: y, width: right - textX, height: 0.5), Palette.hairline)
    }

    /// A category total on one line: dot, name, share bar, percentage and amount.
    private func shareRow(_ row: FinancialReport.Row, share: Double) {
        let padding: CGFloat = 7
        let textX = margin + 16
        let title = text(row.title, 10.5, weight: .medium)
        let value = text(row.value, 10.5, weight: .semibold, color: Palette.text(row.tone), mono: true)
        let height = max(lineHeight(title), lineHeight(value))
        ensure(padding * 2 + height)
        let top = y + padding
        let center = top + height / 2
        // Fixed columns, so bars and percentages line up down the table.
        let valueColumn = max(measure(value), 76)
        let percentColumn: CGFloat = 34
        let titleColumn = width * 0.4
        let barX = textX + titleColumn + 12
        let barWidth = right - valueColumn - 14 - percentColumn - 12 - barX

        fill(CGRect(x: margin + 1, y: center - 4, width: 8, height: 8), Palette.category(row.color), radius: 4)
        line(title, x: textX, top: top, maxWidth: titleColumn)
        fill(CGRect(x: barX, y: center - 3, width: barWidth, height: 6), Palette.track, radius: 3)
        if share > 0 {
            fill(CGRect(x: barX, y: center - 3, width: max(6, barWidth * min(share, 1)), height: 6),
                 Palette.category(row.color), radius: 3)
        }
        if let trailing = row.trailing {
            let string = text(trailing, 9, color: Palette.secondary, mono: true)
            line(string, x: right - valueColumn - 14, top: center - lineHeight(string) / 2, maxWidth: percentColumn, alignRight: true)
        }
        line(value, x: right, top: top, maxWidth: valueColumn, alignRight: true)
        y = top + height + padding
        fill(CGRect(x: textX, y: y, width: right - textX, height: 0.5), Palette.hairline)
    }

    private func paragraph(_ string: NSAttributedString) {
        // Short paragraphs move whole to the next page rather than split.
        let height = textHeight(string, width: width)
        if height <= bodyBottom - pageTop { ensure(height) }
        flow(string, x: margin, width: width)
        y += 6
    }

    /// Wraps text across as many pages as it needs, never clipping a line.
    private func flow(_ string: NSAttributedString, x: CGFloat, width: CGFloat) {
        guard string.length > 0 else { return }
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        var offset = 0
        while offset < string.length {
            if bodyBottom - y < 20 { newPage() }
            let available = bodyBottom - y
            let path = CGPath(rect: flipped(CGRect(x: x, y: y, width: width, height: available)), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else {
                if y <= pageTop { break }
                newPage()
                continue
            }
            if let context {
                context.saveGState()
                context.textMatrix = .identity
                CTFrameDraw(frame, context)
                context.restoreGState()
            }
            y += ceil(CTFramesetterSuggestFrameSizeWithConstraints(framesetter, visible, nil,
                                                                  CGSize(width: width, height: .greatestFiniteMagnitude), nil).height)
            offset += visible.length
            if offset < string.length { newPage() }
        }
    }

    // MARK: - Text

    private func font(_ size: CGFloat, _ weight: Weight, mono: Bool) -> CTFont {
        let key = "\(size)-\(weight.rawValue)-\(mono)"
        if let font = fonts[key] { return font }
        let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        var attributes: [CFString: Any] = [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight.rawValue]]
        if mono {
            // Number spacing: monospaced, so amounts line up.
            attributes[kCTFontFeatureSettingsAttribute] = [[kCTFontFeatureTypeIdentifierKey: 6,
                                                           kCTFontFeatureSelectorIdentifierKey: 0]]
        }
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), attributes as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        fonts[key] = font
        return font
    }

    private func text(_ string: String, _ size: CGFloat, weight: Weight = .regular, color: CGColor = Palette.ink,
                      mono: Bool = false, kern: CGFloat = 0) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size, weight, mono: mono),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        if kern != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = kern }
        return NSAttributedString(string: string, attributes: attributes)
    }

    /// Text at `size`, shrunk a point at a time until it fits on one line of `width`.
    private func fitted(_ string: String, size: CGFloat, minimum: CGFloat, weight: Weight, color: CGColor,
                        mono: Bool = false, width: CGFloat) -> NSAttributedString {
        var size = size
        var result = text(string, size, weight: weight, color: color, mono: mono)
        while size > minimum && measure(result) > width {
            size -= 1
            result = text(string, size, weight: weight, color: color, mono: mono)
        }
        return result
    }

    private func measure(_ string: NSAttributedString) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil))
    }

    private func lineHeight(_ string: NSAttributedString) -> CGFloat {
        var ascent: CGFloat = 0, descent: CGFloat = 0
        CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), &ascent, &descent, nil)
        return ceil(ascent + descent)
    }

    private func textHeight(_ string: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterCreateWithAttributedString(string), CFRange(), nil,
                                                          CGSize(width: width, height: .greatestFiniteMagnitude), nil).height)
    }

    /// Draws one line from `top`, truncated with an ellipsis past `maxWidth`; with `alignRight`,
    /// `x` is the right edge.
    private func line(_ string: NSAttributedString, x: CGFloat, top: CGFloat, maxWidth: CGFloat, alignRight: Bool = false) {
        guard let context, string.length > 0 else { return }
        var ctLine = CTLineCreateWithAttributedString(string)
        var ascent: CGFloat = 0
        var lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, nil, nil))
        if lineWidth > maxWidth {
            let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: string.attributes(at: 0, effectiveRange: nil)))
            if let truncated = CTLineCreateTruncatedLine(ctLine, Double(max(maxWidth, 1)), .end, token) {
                ctLine = truncated
                lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
            }
        }
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: alignRight ? x - lineWidth : x, y: Self.page.height - top - ascent)
        CTLineDraw(ctLine, context)
    }

    // MARK: - Shapes

    private func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: Self.page.height - rect.maxY, width: rect.width, height: rect.height)
    }

    private func fill(_ rect: CGRect, _ color: CGColor, radius: CGFloat = 0) {
        guard let context, rect.width > 0, rect.height > 0 else { return }
        let corner = min(radius, rect.width / 2, rect.height / 2)
        context.setFillColor(color)
        context.addPath(CGPath(roundedRect: flipped(rect), cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.fillPath()
    }
}
