import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

// Run from any directory with: swift "/path/to/Artwork Source/RenderPlacements.swift"
let source = URL(fileURLWithPath: #filePath).standardizedFileURL.deletingLastPathComponent()
let media = source.deletingLastPathComponent()
let output = media.appendingPathComponent("Header and Search Results", isDirectory: true)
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
export(media.appendingPathComponent("Header and Search Preview.jpg"), width: 848, height: 250, scale: 2) { context in
    context.setFillColor(CGColor(gray: 0.98, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 848, height: 250))
    for (url, crop, label, x) in [(headerURL, headerCrop, "Product page header", CGFloat(16)),
                                 (searchURL, searchCrop, "Search results", CGFloat(432))] {
        lettering(label, font: "AvenirNext-DemiBold", size: 17, x: x, baseline: 28, maxWidth: 400, on: context)
        let frame = CGRect(x: x, y: 43, width: 400, height: 400 * crop.height / crop.width)
        draw(loadImage(url).cropping(to: crop)!, in: frame, on: context)
    }
}
