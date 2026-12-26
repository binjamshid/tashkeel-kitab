// Run from the repository root with xcrun swift ios/Tools/RenderIcon.swift.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let destination = URL(fileURLWithPath: "ios/Resources/Assets.xcassets/AppIcon.appiconset")
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: Int) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [1])!
}

func render(dark: Bool) {
    let image = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    image.translateBy(x: 0, y: 1024)
    image.scaleBy(x: 1, y: -1)
    let background = (dark ? [0x193451, 0x0A192F, 0x050B17] : [0x49C8FB, 0x087BEB, 0x1341AF]).map(color)
    image.drawLinearGradient(CGGradient(colorsSpace: space, colors: background as CFArray,
                                        locations: [0, 0.52, 1])!,
                             start: .init(x: 180, y: 0), end: .init(x: 850, y: 1024),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    image.translateBy(x: 512, y: 512)
    image.rotate(by: -.pi / 15)
    image.translateBy(x: -512, y: -512)

    // A continuous shadda under a slanted fatha. Both strokes have a soft, broad pen tip.
    let shadda = CGMutablePath()
    shadda.move(to: .init(x: 257, y: 508))
    shadda.addCurve(to: .init(x: 378, y: 723), control1: .init(x: 223, y: 660),
                    control2: .init(x: 274, y: 723))
    shadda.addCurve(to: .init(x: 512, y: 477), control1: .init(x: 485, y: 723),
                    control2: .init(x: 530, y: 625))
    shadda.addCurve(to: .init(x: 652, y: 694), control1: .init(x: 525, y: 623),
                    control2: .init(x: 553, y: 694))
    shadda.addCurve(to: .init(x: 764, y: 453), control1: .init(x: 753, y: 694),
                    control2: .init(x: 795, y: 599))
    let fatha = CGMutablePath()
    fatha.move(to: .init(x: 352, y: 304))
    fatha.addLine(to: .init(x: 681, y: 253))
    for (path, weight, rgb) in [(shadda, 106.0, dark ? 0x57B3FF : 0xFFFFFF),
                                (fatha, 90.0, dark ? 0x8DE5FF : 0xBCF4FF)] {
        image.saveGState()
        image.setShadow(offset: .init(width: 0, height: -10), blur: 20,
                        color: CGColor(red: 0, green: 0.15, blue: 0.45, alpha: 0.16))
        image.setStrokeColor(color(rgb))
        image.setLineWidth(weight)
        image.setLineCap(.round)
        image.setLineJoin(.round)
        image.addPath(path)
        image.strokePath()
        image.restoreGState()
    }
    let url = destination.appendingPathComponent(dark ? "AppIconDark.png" : "AppIcon.png")
    let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(output, image.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(output))
}

render(dark: false)
render(dark: true)
