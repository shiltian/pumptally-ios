import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

// With no arguments, refresh the two illustrated placements and their preview.
// The full media generator renders all stills into a temporary directory.
let source = URL(fileURLWithPath: #filePath).standardizedFileURL.deletingLastPathComponent()
let media = source.deletingLastPathComponent()
let destination: URL
let includeGallery = CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--all"
if includeGallery {
    destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
} else {
    precondition(CommandLine.arguments.count == 1, "Usage: swift RenderPlacements.swift [--all output-directory]")
    destination = media
}
let output = destination.appendingPathComponent("Header and Search Results", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let ink = CGColor(srgbRed: 0.073, green: 0.181, blue: 0.173, alpha: 1)

func loadImage(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fatalError("Cannot read image at \(url.path)") }
    return image
}

// All layout and cropping coordinates have their origin at the top left.
func export(_ url: URL, width: CGFloat = 960, height: CGFloat, scale: CGFloat = 4, paint: (CGContext) -> Void) {
    let context = CGContext(
        data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.translateBy(x: 0, y: height * scale)
    context.scaleBy(x: scale, y: -scale)
    context.interpolationQuality = .high
    paint(context)

    let format: UTType = url.pathExtension == "jpg" ? .jpeg : .png
    let file = CGImageDestinationCreateWithURL(url as CFURL, format.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(file), "Cannot write \(url.path)")
}

func draw(_ image: CGImage, in rect: CGRect, on context: CGContext) {
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

// Keep the nozzle in proportion inside Apple's centered crop. The margins of
// the painting supply the extra car body and paper visible on wider devices.
func placeIllustration(_ image: CGImage, subject: CGRect, placement: CGRect, height: CGFloat, on context: CGContext) {
    let xs = [0, subject.minX, subject.maxX, CGFloat(image.width)]
    let ys = [0, subject.minY, subject.maxY, CGFloat(image.height)]
    let dx: [CGFloat] = [0, placement.minX, placement.maxX, 960]
    let dy: [CGFloat] = [0, placement.minY, placement.maxY, height]
    for row in 0..<3 {
        for column in 0..<3 {
            let area = CGRect(x: xs[column], y: ys[row], width: xs[column + 1] - xs[column], height: ys[row + 1] - ys[row])
            let frame = CGRect(x: dx[column], y: dy[row], width: dx[column + 1] - dx[column], height: dy[row + 1] - dy[row])
            draw(image.cropping(to: area)!, in: frame, on: context)
        }
    }
}

func lettering(_ value: String, font name: String, size: CGFloat, x: CGFloat, baseline: CGFloat,
               maxWidth: CGFloat, on context: CGContext) {
    guard let font = NSFont(name: name, size: size) else { fatalError("Missing font \(name)") }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [
        .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
    ]))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    let scale = min(1, maxWidth / width)
    context.saveGState()
    context.translateBy(x: x, y: baseline)
    context.scaleBy(x: scale, y: -scale)
    context.textMatrix = .identity
    context.textPosition = .zero
    CTLineDraw(line, context)
    context.restoreGState()
}

let refueling = loadImage(source.appendingPathComponent("At the Fuel Door.png"))
let pump = loadImage(source.appendingPathComponent("Back at the Pump.png"))
let receipt = loadImage(media.appendingPathComponent("Simulator Originals/01-iPhone-Dynamic-Island-Large/saved-fill-up-v1.8.png"))
precondition(refueling.width == 1915 && refueling.height == 821)
precondition(pump.width == 1536 && pump.height == 1024)
precondition(receipt.width == 1320 && receipt.height == 2868)

let headerURL = output.appendingPathComponent("Product-Page-Header-3840x1646.png")
let searchURL = output.appendingPathComponent("Search-Results-3840x2560.png")

export(headerURL, height: 411.5) { context in
    placeIllustration(refueling, subject: CGRect(x: 260, y: 136, width: 740, height: 547),
                      placement: CGRect(x: 253, y: 103.5, width: 259, height: 191.5), height: 411.5, on: context)
    lettering("Log every", font: "IowanOldStyle-Bold", size: 46, x: 500, baseline: 172, maxWidth: 176, on: context)
    lettering("fill-up.", font: "IowanOldStyle-BoldItalic", size: 61, x: 497, baseline: 235, maxWidth: 176, on: context)
    context.setFillColor(ink.copy(alpha: 0.48)!)
    context.fill(CGRect(x: 501, y: 252, width: 175, height: 0.75))
    lettering("10.00 gal  ·  300 mi", font: "Menlo-Regular", size: 12.5, x: 501, baseline: 272, maxWidth: 175, on: context)
}

export(searchURL, height: 640) { context in
    placeIllustration(pump, subject: CGRect(x: 214, y: 246, width: 526, height: 576),
                      placement: CGRect(x: 195, y: 158.25, width: 289.25, height: 316.75), height: 640, on: context)
    lettering("Fill-up record", font: "IowanOldStyle-Bold", size: 44, x: 457, baseline: 239, maxWidth: 283, on: context)
    let detailCrop = CGRect(x: 48, y: 880, width: 1224, height: 821)
    let details = receipt.cropping(to: detailCrop)!
    let frame = CGRect(x: 457, y: 251, width: 282, height: 282 * detailCrop.height / detailCrop.width)
    let outline = CGPath(roundedRect: frame, cornerWidth: 12, cornerHeight: 12, transform: nil)
    context.saveGState()
    context.addPath(outline)
    context.clip()
    draw(details, in: frame, on: context)
    context.restoreGState()
    context.addPath(outline)
    context.setLineWidth(0.6)
    context.setStrokeColor(ink.copy(alpha: 0.27)!)
    context.strokePath()
}

// Apple's art safe areas for the two full-resolution exports.
let headerCrop = CGRect(x: 1097, y: 493, width: 1646, height: 661)
let searchCrop = CGRect(x: 836, y: 765, width: 2168, height: 1030)
export(destination.appendingPathComponent("Header and Search Preview.jpg"), width: 848, height: 250, scale: 2) {
    context in
    context.setFillColor(CGColor(gray: 0.98, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 848, height: 250))
    for (url, crop, label, x) in [(headerURL, headerCrop, "Product page header", CGFloat(16)),
                                 (searchURL, searchCrop, "Search results", CGFloat(432))] {
        lettering(label, font: "AvenirNext-DemiBold", size: 17, x: x, baseline: 28, maxWidth: 400, on: context)
        let frame = CGRect(x: x, y: 43, width: 400, height: 400 * crop.height / crop.width)
        draw(loadImage(url).cropping(to: crop)!, in: frame, on: context)
    }
}

// MARK: - Screenshot gallery

let gallerySpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ c: CGContext, _ path: CGPath, _ tint: CGColor) {
    c.setFillColor(tint)
    c.addPath(path)
    c.fillPath()
}

func gradient(_ c: CGContext, _ shades: [CGColor], _ start: CGPoint, _ end: CGPoint) {
    let gradient = CGGradient(colorsSpace: gallerySpace, colors: shades as CFArray, locations: nil)!
    c.drawLinearGradient(
        gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func label(
    _ c: CGContext, _ value: String, x: CGFloat, baseline: CGFloat, size: CGFloat, weight: NSFont.Weight,
    tint: CGColor, width: CGFloat, kern: CGFloat = 0
) {
    var fontSize = size
    func makeLine() -> CTLine {
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .kern: kern,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): tint,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
    }
    var line = makeLine()
    let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
    if lineWidth > width {
        fontSize *= width / lineWidth * 0.995
        line = makeLine()
    }
    c.saveGState()
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    c.textPosition = CGPoint(x: x, y: baseline)
    CTLineDraw(line, c)
    c.restoreGState()
}

struct Card {
    let raw: String
    let output: String
    let heading: [String]
    let subtitle: String
    let background: [UInt32]
    let foreground: UInt32
    let accent: UInt32
    let quiet: UInt32
    let light: Bool
}

let cards: [Card] = [
    .init(
        raw: "dashboard", output: "01-know-your-fuel-costs",
        heading: ["Know your", "fuel costs."], subtitle: "Spending, miles, and MPG at a glance.",
        background: [0x071722, 0x0A4247, 0x0A2939], foreground: 0xF8FFFE, accent: 0x73F0DB, quiet: 0xBDE2DF,
        light: false),
    .init(
        raw: "log", output: "02-log-a-fill-up",
        heading: ["Log a fill-up", "with less typing."], subtitle: "Enter two values and get the third automatically.",
        background: [0xD8F9F0, 0xA0DED4, 0x64C4C3], foreground: 0x092D33, accent: 0x12625F, quiet: 0x23585D, light: true
    ),
    .init(
        raw: "trends", output: "03-see-your-mpg-trends",
        heading: ["See how your", "MPG changes."], subtitle: "Explore mileage, cost, and price trends.",
        background: [0x15172E, 0x353061, 0x222247], foreground: 0xFBF8FF, accent: 0xD0BCFF, quiet: 0xDAD5F0,
        light: false),
    .init(
        raw: "history", output: "04-find-a-fill-up",
        heading: ["Find any", "fill-up."], subtitle: "Search by note, cost, or odometer reading.",
        background: [0xFFF0DA, 0xF8D9B1, 0xE8AB7D], foreground: 0x3A271D, accent: 0x913A20, quiet: 0x6B4B3D, light: true
    ),
    .init(
        raw: "garage", output: "05-track-every-vehicle",
        heading: ["One log for", "every car."], subtitle: "Give each vehicle its own fuel history.",
        background: [0x0B252C, 0x215653, 0x153B3D], foreground: 0xECFBF7, accent: 0xAAEEC8, quiet: 0xC0DED6,
        light: false),
    .init(
        raw: "summary", output: "06-see-each-fill-up-summary",
        heading: ["See what that", "fill-up cost you."], subtitle: "Get MPG, distance, and cost per mile after saving.",
        background: [0xF3EFFF, 0xD9CAF7, 0xB7A9E7], foreground: 0x2D214C, accent: 0x604098, quiet: 0x514373, light: true
    ),
]

func backdrop(_ c: CGContext, _ card: Card, h: CGFloat) {
    gradient(c, card.background.map { color($0) }, CGPoint(x: 140, y: 0), CGPoint(x: 970, y: h))
    let glow = CGGradient(
        colorsSpace: gallerySpace,
        colors: [
            color(card.accent, card.light ? 0.13 : 0.21), color(card.accent, 0),
        ] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(
        glow, startCenter: CGPoint(x: 940, y: h * 0.35), startRadius: 20,
        endCenter: CGPoint(x: 940, y: h * 0.35), endRadius: 815, options: [])
    for index in 0..<6 {
        let gap = CGFloat(index) * 44
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 1120 + gap, y: h * 0.18 - gap * 0.65))
        path.addCurve(
            to: CGPoint(x: -110 - gap, y: h * 0.98 + gap * 0.58),
            control1: CGPoint(x: 530 + gap, y: h * 0.40),
            control2: CGPoint(x: 680 + gap * 0.5, y: h * 0.78 + gap * 0.5))
        c.setStrokeColor(color(card.accent, index == 2 ? 0.30 : 0.13))
        c.setLineWidth(index == 2 ? 2.6 : 1.4)
        c.setLineDash(phase: 0, lengths: index == 2 ? [22, 21] : [])
        c.addPath(path)
        c.strokePath()
    }
    c.setLineDash(phase: 0, lengths: [])
}

func panel(
    _ c: CGContext, _ screenshot: CGImage, x: CGFloat, y: CGFloat, width: CGFloat,
    shownHeight: CGFloat? = nil, radius: CGFloat = 49
) {
    let fullHeight = width * CGFloat(screenshot.height) / CGFloat(screenshot.width)
    let content = CGRect(x: x, y: y, width: width, height: shownHeight ?? fullHeight)
    let frame = rounded(content.insetBy(dx: -10, dy: -10), radius + 10)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -26), blur: 69, color: color(0x010709, 0.51))
    fill(c, frame, color(0x101B23))
    c.restoreGState()
    c.setStrokeColor(color(0xF6FFFF, 0.22))
    c.setLineWidth(1.6)
    c.addPath(frame)
    c.strokePath()
    c.saveGState()
    c.addPath(rounded(content, radius))
    c.clip()
    draw(screenshot, in: CGRect(x: x, y: y, width: width, height: fullHeight), on: c)
    c.restoreGState()
}

func galleryCard(_ output: URL, card: Card, capture: CGImage, wagon: CGImage, icon: CGImage) {
    let width = CGFloat(capture.width)
    let scale = width / 1000
    let height = CGFloat(capture.height) / scale
    let tall = height >= 1940
    let titleSize: CGFloat = tall ? 99 : 83
    let titleBaseline: CGFloat = tall ? 219 : 173
    let titleLineHeight = titleSize * 0.99
    let subtitleBaseline = titleBaseline + titleLineHeight + (tall ? 76 : 57)
    let deviceTop = subtitleBaseline + (tall ? 82 : 59)
    let gutter: CGFloat = 77
    export(output, width: width, height: CGFloat(capture.height), scale: 1) { c in
        c.scaleBy(x: scale, y: scale)
        backdrop(c, card, h: height)
        let iconSize: CGFloat = tall ? 49 : 42
        let iconTop: CGFloat = tall ? 60 : 41
        c.saveGState()
        let iconRect = CGRect(x: gutter, y: iconTop, width: iconSize, height: iconSize)
        c.addPath(rounded(iconRect, iconSize * 0.23))
        c.clip()
        draw(icon, in: iconRect, on: c)
        c.restoreGState()
        label(
            c, "PumpTally", x: gutter + iconSize + 15, baseline: iconTop + iconSize * 0.72,
            size: tall ? 34 : 29, weight: .semibold, tint: color(card.foreground), width: 320, kern: -0.7)

        for (index, line) in card.heading.enumerated() {
            label(
                c, line, x: gutter - 3, baseline: titleBaseline + CGFloat(index) * titleLineHeight,
                size: titleSize, weight: .heavy, tint: color(index == 0 ? card.foreground : card.accent),
                width: 853, kern: tall ? -4.0 : -3.4)
        }
        label(
            c, card.subtitle, x: gutter, baseline: subtitleBaseline, size: tall ? 35 : 32, weight: .medium,
            tint: color(card.quiet), width: 847, kern: -0.55)

        if card.raw == "garage" {
            let seenHeight = min((height - deviceTop) * 0.53, 820)
            panel(c, capture, x: 100, y: deviceTop, width: 742, shownHeight: seenHeight, radius: 35)
            panel(
                c, wagon, x: 207, y: deviceTop + seenHeight + 3, width: 703,
                shownHeight: height - deviceTop - seenHeight - 78, radius: 35)
        } else {
            let ratio = CGFloat(capture.height) / CGFloat(capture.width)
            let maxHeight = height - deviceTop - 63
            let deviceWidth = min(tall ? 827 : 849, maxHeight / ratio)
            panel(
                c, capture, x: (1000 - deviceWidth) / 2, y: deviceTop, width: deviceWidth,
                radius: tall ? 47 : 39)
        }
    }
}

func renderContactSheet(_ images: [CGImage], named name: String) {
    let columns = 3
    let rows = (images.count + columns - 1) / columns
    let width = 324
    let height = 704
    let spacing = 18
    let margin = 26
    let sheetWidth = CGFloat(columns * (width + spacing) - spacing + 2 * margin)
    let sheetHeight = CGFloat(rows * (height + spacing) - spacing + 2 * margin)
    export(destination.appendingPathComponent(name), width: sheetWidth, height: sheetHeight, scale: 1) { context in
        context.setFillColor(color(0x101925))
        context.fill(CGRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
        for (index, image) in images.enumerated() {
            let x = margin + (index % columns) * (width + spacing)
            let y = margin + (index / columns) * (height + spacing)
            draw(image, in: CGRect(x: x, y: y, width: width, height: height), on: context)
        }
    }
}

func renderGallery() throws {
    let repository = media.deletingLastPathComponent().deletingLastPathComponent()
    let icon = loadImage(repository.appendingPathComponent("PumpTally/Assets.xcassets/AppIcon.appiconset/icon.png"))
    let screenshots = destination.appendingPathComponent("App Previews and Screenshots/Screenshots")
    let devices: [(folder: String, width: Int, height: Int)] = [
        ("01-iPhone-Dynamic-Island-Large", 1320, 2868),
        ("02-iPhone-Dynamic-Island-Medium", 1206, 2622),
        ("03-iPhone-Face-ID-Large", 1284, 2778),
        ("04-iPhone-Face-ID-Medium", 1170, 2532),
        ("05-iPhone-Home-Button-Medium", 750, 1334),
        ("06-iPhone-Duo-Outer", 1398, 2034),
    ]
    var reviewImages: [CGImage] = []
    for (index, device) in devices.enumerated() {
        let originals = media.appendingPathComponent("Simulator Originals").appendingPathComponent(device.folder)
        let folder = screenshots.appendingPathComponent(device.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        func capture(_ name: String) -> CGImage {
            let url = originals.appendingPathComponent(name + ".png")
            let image = loadImage(url)
            precondition(
                image.width == device.width && image.height == device.height,
                "Unexpected Simulator dimensions for \(url.path)")
            return image
        }

        let wagon = capture("wagon")
        for card in cards {
            let file = folder.appendingPathComponent(card.output + ".png")
            galleryCard(file, card: card, capture: capture(card.raw), wagon: wagon, icon: icon)
            if index == 0 {
                reviewImages.append(loadImage(file))
            }
        }
    }
    renderContactSheet(reviewImages, named: "Gallery Preview.jpg")
    renderContactSheet(Array(reviewImages.prefix(3)), named: "First Three Screenshots.jpg")
}

if includeGallery {
    try renderGallery()
}
