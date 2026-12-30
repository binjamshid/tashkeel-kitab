import Compression
import Foundation

/// Development check for licensed local faces. Discard all generated outlines.
@main
struct CheckWorkshop {
    enum Failure: Error { case invalidInputs, roundTrip, changedSource }
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count > 2 else { throw Failure.invalidInputs }
        let compressed = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        let rules = try compressed.wkCodec(COMPRESSION_BROTLI, size: FontWorkshopPin.length)
        var errors = 0
        for (index, path) in args.dropFirst(2).enumerated() {
            do {
                try autoreleasepool {
                    let url = URL(fileURLWithPath: path)
                    let data = try Data(contentsOf: url)
                    let face = try WorkshopFace(data: data, index: 0)
                    let product = try face.convert(family: "Shaping Sample", web: true, authorized: true, pack: rules)
                    guard let web = product.files[product.name + ".woff2"],
                          let desktop = product.files[product.name + ".ttf"] ?? product.files[product.name + ".otf"],
                          try WorkshopFile.read(web).sfnt() == desktop else { throw Failure.roundTrip }
                    guard try Data(contentsOf: url) == data else { throw Failure.changedSource }
                    print("Face \(index + 1) verified with \(face.axes.count) axes. Desktop \(desktop.count), web \(web.count) bytes.")
                }
            } catch {
                print("Face \(index + 1) failed: \(error)")
                errors += 1
            }
        }
        if errors != 0 { exit(1) }
    }
}
