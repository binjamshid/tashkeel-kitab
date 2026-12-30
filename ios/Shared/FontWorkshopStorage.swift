import CoreText
import Foundation

struct WorkshopProduct: @unchecked Sendable {
    let face: CTFont
    let name: String
    let files: [String: Data]
    let sourceDigest: String
    let index: Int

    func package() throws -> [String: Data] {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: "txt"),
            let license = try? Data(contentsOf: url), !license.isEmpty
        else { throw WorkshopError.rules }
        let manifest: [String: Any] = [
            "schema": 1, "faceIndex": index, "sourceSHA256": sourceDigest,
            "ruleSHA256": FontWorkshopPin.sha256, "outputsSHA256": files.mapValues { $0.wkHash },
            "verification": "CoreText/default+ar/glyphs+positions+advances", "status": "verified",
        ]
        var result = files
        if sourceDigest == WorkshopStorage.sampleDigest {
            guard let url = Bundle.main.url(forResource: "OFL", withExtension: "txt"),
                let notice = try? Data(contentsOf: url),
                notice.wkHash == "5a65f13a30c35a44bf8c0576319738e39c16a8ac5dce9e2460022627b672ca40"
            else { throw WorkshopError.rules }
            result["OFL.txt"] = notice
        }
        result["manifest.json"] = try JSONSerialization.data(
            withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        result["Prediction-LICENSE.txt"] = license
        return result
    }
}

enum WorkshopStorage {
    static let sampleDigest = "5a567554f823e7f46ffff2591472772242b873677e52755d069d3c351278289c"

    private static func local(_ url: URL) throws {
        guard url.isFileURL, (url.host ?? "").isEmpty, url.pathExtension.lowercased() != "icloud"
        else { throw WorkshopError.cloud }
        let values = try url.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
            .isSymbolicLinkKey, .volumeIsLocalKey,
        ])
        guard values.isSymbolicLink != true, values.volumeIsLocal != false,
            values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus == .current
        else {
            throw WorkshopError.cloud
        }
    }

    static func read(_ url: URL) throws -> Data {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        try local(url)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else { throw WorkshopError.read }
        guard size <= WorkshopFile.maxFile else { throw WorkshopError.limit }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var bytes = Data()
        while bytes.count <= size {
            try Task.checkCancellation()
            guard let block = try file.read(upToCount: min(262144, size + 1 - bytes.count)), !block.isEmpty else {
                break
            }
            bytes.append(block)
        }
        guard bytes.count == size else { throw WorkshopError.read }
        return bytes
    }

    // Stage beside the destination. One non-replacing directory move publishes
    // the entire set. A failed second write cannot replace a previous export.
    static func save(
        _ files: [String: Data], name: String, to parent: URL,
        write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .withoutOverwriting) }
    ) throws -> String {
        let granted = parent.startAccessingSecurityScopedResource()
        defer { if granted { parent.stopAccessingSecurityScopedResource() } }
        try local(parent)
        let fm = FileManager.default
        let id = UUID().uuidString
        let staging = parent.appendingPathComponent(".workshop-" + id, isDirectory: true)
        guard !files.isEmpty, !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
            throw WorkshopError.write
        }
        let destination = parent.appendingPathComponent(name + "-" + String(id.prefix(8)), isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var committed = false
        defer { if !committed { try? fm.removeItem(at: staging) } }
        for (filename, data) in files.sorted(by: { $0.key < $1.key }) {
            try Task.checkCancellation()
            guard !filename.isEmpty, !filename.contains("/"), !filename.hasPrefix(".") else {
                throw WorkshopError.write
            }
            let target = staging.appendingPathComponent(filename)
            try write(data, target)
            guard try Data(contentsOf: target).wkHash == data.wkHash else { throw WorkshopError.write }
        }
        try Task.checkCancellation()
        try fm.moveItem(at: staging, to: destination)
        committed = true
        return destination.lastPathComponent
    }
}
