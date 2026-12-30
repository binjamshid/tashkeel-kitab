import Compression
import CoreText
import Foundation
import XCTest

final class FontWorkshopTests: XCTestCase {
    private func fixture(_ name: String, _ ext: String, _ path: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url =
            Bundle(for: Self.self).url(forResource: name, withExtension: ext)
            ?? Bundle.main.url(forResource: name, withExtension: ext)
            ?? root.appendingPathComponent(path)
        return try Data(contentsOf: url)
    }

    private func base() throws -> Data {
        let bytes = try fixture("Kitab-Regular", "woff2", "base/Kitab-Regular.woff2")
        XCTAssertEqual(bytes.wkHash, "5a567554f823e7f46ffff2591472772242b873677e52755d069d3c351278289c")
        return bytes
    }

    func testGenerateReopenAndProtectNativeLayout() throws {
        let input = try base()
        let base = try WorkshopFace(data: input, index: 0)
        XCTAssertNil(base.issue)
        XCTAssertEqual(CTFontGetGlyphCount(base.original), TashkeelEngine.nativeGlyphCount)
        let packed = try fixture("WorkshopRules", "br", "ios/Resources/WorkshopRules.br")
        var rules = try packed.wkCodec(COMPRESSION_BROTLI, size: FontWorkshopPin.length)
        let product = try base.convert(family: "Local Proof", web: true, authorized: true, pack: rules)
        let desktop = try XCTUnwrap(product.files[product.name + ".ttf"])
        let web = try XCTUnwrap(product.files[product.name + ".woff2"])
        let packaged = try product.package()
        let license = try XCTUnwrap(packaged["OFL.txt"])
        XCTAssertEqual(license.wkHash, "5a65f13a30c35a44bf8c0576319738e39c16a8ac5dce9e2460022627b672ca40")
        XCTAssertNotNil(packaged["Prediction-LICENSE.txt"])
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(packaged["manifest.json"]))
                                     as? [String: Any])
        XCTAssertEqual(metadata["sourceSHA256"] as? String, input.wkHash)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let saved = try WorkshopStorage.save(packaged, name: product.name, to: folder)
        let copy = folder.appendingPathComponent(saved)
        for (name, bytes) in packaged {
            XCTAssertEqual(try WorkshopStorage.read(copy.appendingPathComponent(name)).wkHash, bytes.wkHash)
        }
        XCTAssertEqual(try self.base(), input)
        let reopened = try WorkshopFile.read(desktop)
        XCTAssertEqual(try WorkshopFile.read(web).sfnt(), desktop)
        XCTAssertEqual(desktop.wkSum, 0xb1b0afba)
        if try rules.wk32(0) == 0x544b5031 {
            XCTAssertEqual(CTFontGetGlyphCount(product.face), CTFontGetGlyphCount(base.original) + 761)
        } else {
            var reader = WorkshopReader(data: rules)
            XCTAssertEqual(try reader.number(4), 0x544b5032)
            _ = try reader.vector()
            let mode = try reader.number()
            XCTAssertTrue([1, 2, 3].contains(mode))
            let hasSequence = mode == 2 || mode == 3
            let decoded = try WorkshopRules(font: base.original, data: rules)
            XCTAssertEqual(decoded.mode.rawValue, mode)
            let classes = try reader.vector()
            XCTAssertEqual(Array(classes.prefix(761)), Array(repeating: 1, count: 761))
            XCTAssertTrue(classes.contains(2))
            XCTAssertTrue(classes.dropFirst(761).allSatisfy { $0 == 2 || (hasSequence && $0 == 3) })
            // Sequence and sense lookups use exactly two transient marks.
            XCTAssertEqual(classes.filter { $0 == 3 }.count, hasSequence ? 2 : 0)
            XCTAssertEqual(decoded.extraClasses, classes)
            let first = CTFontGetGlyphCount(base.original)
            XCTAssertEqual(CTFontGetGlyphCount(product.face), first + classes.count)

            // Walk the reopened GDEF independently of the rule decoder.
            let gdef = try reopened.table("GDEF")
            let offset = try gdef.wk16(4)
            XCTAssertEqual(try gdef.wk16(offset), 2)
            var actual = [Int]()
            for i in 0..<(try gdef.wk16(offset + 2)) {
                let p = offset + 4 + 6 * i
                let start = max(first, try gdef.wk16(p)), end = try gdef.wk16(p + 2)
                if end < first { continue }
                XCTAssertEqual(start, first + actual.count)
                let value = try gdef.wk16(p + 4)
                if start <= end { actual += Array(repeating: value, count: end - start + 1) }
            }
            XCTAssertEqual(actual, classes)
        }
        for tag in ["GPOS", "cmap", "glyf", "OS/2"] {
            XCTAssertEqual(try reopened.table(tag), try base.file.table(tag))
        }
        guard case .duplicate = try WorkshopFace(data: desktop, index: 0).issue else {
            return XCTFail("Second conversion must be refused")
        }
        rules[0] ^= 1
        XCTAssertThrowsError(try WorkshopRules(font: base.original, data: rules))
        rules[0] ^= 1
        rules[3] ^= 3  // Swap TKP1 and TKP2. A different supported magic still invalidates the pin.
        XCTAssertThrowsError(try WorkshopRules(font: base.original, data: rules))
        XCTAssertEqual(input.wkHash, product.sourceDigest)
    }

    func testPermissionAndDamagedTables() throws {
        let face = try WorkshopFace(data: base(), index: 0)
        XCTAssertThrowsError(try face.convert(family: "Local Proof", web: false, authorized: false))
        var restricted = face.file
        try restricted.tables["OS/2"]?.wkSet(8, 2)
        let copy = try WorkshopFace(data: restricted.sfnt(), index: 0)
        guard case .permission = copy.issue else { return XCTFail("Restricted face must not export") }
        XCTAssertThrowsError(try copy.convert(family: "Local Proof", web: false, authorized: true))
        var corrupt = try face.file.sfnt()
        try corrupt.wkSet(20, 0xfffffff0, bytes: 4)
        XCTAssertThrowsError(try WorkshopFile.read(corrupt))
        var oversized = try base()
        try oversized.wkSet(16, WorkshopFile.maxExpanded + 1, bytes: 4)
        XCTAssertThrowsError(try WorkshopFile.read(oversized))
        XCTAssertThrowsError(try WorkshopFile.read(Data([0, 0, 0])))
    }

    func testCollectionSelectionAndBounds() throws {
        var standalone = try WorkshopFile.read(base()).sfnt()
        var ttc = Data("ttcf".utf8)
        try ttc.wkWords([1, 0, 0, 2, 0, 20, 0, 20])
        let count = try standalone.wk16(4)
        for i in 0..<count {
            let offset = 20 + 16 * i
            let address = try standalone.wk32(offset)
            try standalone.wkSet(offset, 20 + address, bytes: 4)
        }
        ttc.append(standalone)
        XCTAssertEqual(try WorkshopFile.offsets(ttc), [20, 20])
        XCTAssertEqual(try WorkshopFace(data: ttc, index: 1).index, 1)
        XCTAssertThrowsError(try WorkshopFace(data: ttc, index: 2))
        try ttc.wkSet(16, ttc.count, bytes: 4)
        XCTAssertThrowsError(try WorkshopFile.offsets(ttc))
    }

    func testOfflineSourcesRefuseCloudPlaceholdersAndLinks() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Original.ttf")
        let original = Data("original".utf8)
        try original.write(to: file)
        let link = folder.appendingPathComponent("Alias.ttf")
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        let placeholder = folder.appendingPathComponent(".Offline.ttf.icloud")
        try original.write(to: placeholder)
        for refused in [link, placeholder] {
            XCTAssertThrowsError(try WorkshopStorage.read(refused)) { error in
                guard case WorkshopError.cloud = error else { return XCTFail("Unexpected refusal") }
            }
        }
        XCTAssertEqual(try WorkshopStorage.read(file), original)
    }

    func testCancellationAfterWritingTheLastFilePublishesNothing() async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let original = folder.appendingPathComponent("Original.ttf")
        try Data([0]).write(to: original)
        let task = Task.detached {
            var writes = 0
            do {
                _ = try WorkshopStorage.save(["a.ttf": Data([1]), "b.woff2": Data([2])],
                                             name: "Copy", to: folder) { data, url in
                    try data.write(to: url, options: .withoutOverwriting)
                    writes += 1
                    if writes == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                }
                return false
            } catch is CancellationError {
                return writes == 2
            }
        }
        let cancelled = try await task.value
        XCTAssertTrue(cancelled)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path), ["Original.ttf"])
        XCTAssertEqual(try Data(contentsOf: original), Data([0]))
    }

    func testFailedSecondWriteAndNoncollision() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent("Original.ttf")
        let source = Data("original".utf8)
        try source.write(to: old)
        let files = ["Copy.ttf": Data([1]), "Copy.woff2": Data([2])]
        var writes = 0
        XCTAssertThrowsError(
            try WorkshopStorage.save(files, name: "Copy", to: root) { data, target in
                writes += 1
                if writes == 2 { throw WorkshopError.write }
                try data.write(to: target)
            })
        XCTAssertEqual(writes, 2)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), ["Original.ttf"])
        let first = try WorkshopStorage.save(files, name: "Copy", to: root)
        let second = try WorkshopStorage.save(files, name: "Copy", to: root)
        XCTAssertNotEqual(first, second)
        XCTAssertThrowsError(try WorkshopStorage.save(["../Original.ttf": Data()], name: "Copy", to: root))
        XCTAssertEqual(try Data(contentsOf: old), source)
    }
}
