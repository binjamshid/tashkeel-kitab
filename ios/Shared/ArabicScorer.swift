import Foundation

/// CPU-only replay of scripts/scorer.py. The sorted index and readings stay packed.
struct ArabicScorer: Sendable {
    private let data: Data
    private let count: Int
    private static let header = 16
    private static let stride = 12
    private static let limit = 8 * 1024 * 1024

    init?(url: URL?) {
        guard let url, url.isFileURL, (url.host ?? "").isEmpty,
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize,
              (Self.header...Self.limit).contains(size),
              let bytes = try? Data(contentsOf: url), bytes.count == size,
              bytes.starts(with: "TKSCOR01".utf8),
              let entries = bytes.withUnsafeBytes({ Self.validate($0) }) else { return nil }
        data = bytes
        count = entries
    }

    private static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value >> 1) ^ (value & 1 == 0 ? 0 : 0xedb88320)
        }
        return value
    }

    private static func validate(_ bytes: UnsafeRawBufferPointer) -> Int? {
        let entries = Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self)))
        guard entries > 0, entries <= (bytes.count - header) / 18 else { return nil }
        var crc = UInt32.max
        for b in bytes.dropFirst(header) {
            crc = (crc >> 8) ^ crcTable[Int((crc ^ UInt32(b)) & 255)]
        }
        guard ~crc == UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self)) else {
            return nil
        }
        let start = header + entries * stride
        var position = start
        var last: UInt64 = 0
        for i in 0..<entries {
            let index = header + i * stride
            let key = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: index, as: UInt64.self))
            let offset = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: index + 8, as: UInt32.self))
            guard (i == 0 || key > last), Int(offset) == position - start,
                  position + 4 <= bytes.count,
                  bytes.loadUnaligned(fromByteOffset: position, as: UInt16.self) != 0 else { return nil }
            last = key
            let length = Int(bytes[position + 2]), size = Int(bytes[position + 3])
            position += 4
            guard (1...32).contains(length), (1...8).contains(size),
                  position + size * (length + 1) <= bytes.count else { return nil }
            var total = 0
            for _ in 0..<size {
                guard bytes[position] > 0 else { return nil }
                total += Int(bytes[position])
                position += 1
                for j in 0..<length where bytes[position + j] >= 15 { return nil }
                position += length
            }
            guard total <= 255 else { return nil }
        }
        return position == bytes.count ? entries : nil
    }

    private typealias Scalar = Unicode.Scalar
    private static let alphabet = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".unicodeScalars)
    private static let vowels = Array("ًٌٍَُِْ".unicodeScalars)
    private static let shadda: Scalar = "\u{651}"
    private static let dagger: Scalar = "\u{670}"

    private static func label(_ marks: [Scalar]) -> Int {
        var code = 0
        for mark in marks {
            if mark == shadda { code |= 8 }
            if let index = vowels.firstIndex(of: mark) { code |= index + 1 }
        }
        return code
    }

    private struct Token {
        var letters: [Scalar] = []
        var raw: [[Scalar]] = []
        var codes: [Int] = []
        var utf8: [UInt8] = []

        init?(_ text: String) {
            for scalar in text.unicodeScalars {
                if alphabet.contains(scalar) {
                    guard letters.count < 32 else { return nil }
                    letters.append(scalar)
                    raw.append([])
                    codes.append(0)
                } else {
                    let i = letters.count - 1
                    guard i >= 0, !raw[i].contains(scalar) else { return nil }
                    if let index = vowels.firstIndex(of: scalar) {
                        guard codes[i] & 7 == 0 else { return nil }
                        codes[i] |= index + 1
                    } else if scalar == shadda {
                        codes[i] |= 8
                    } else if scalar != dagger {
                        return nil
                    }
                    guard codes[i] != 15 else { return nil }
                    raw[i].append(scalar)
                }
            }
            guard !letters.isEmpty else { return nil }
            utf8 = Array(String(String.UnicodeScalarView(letters)).utf8)
        }
    }

    private func row(_ bytes: UnsafeRawBufferPointer, _ feature: [UInt8]) -> Int? {
        let key = feature.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            let index = Self.header + mid * Self.stride
            let value = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: index, as: UInt64.self))
            if value == key {
                let offset = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: index + 8, as: UInt32.self))
                return Self.header + count * Self.stride + Int(offset)
            }
            if value < key { low = mid + 1 } else { high = mid }
        }
        return nil
    }

    // Remove only known incompatible readings. Unstored probability remains uncertain.
    private func votes(_ bytes: UnsafeRawBufferPointer, _ feature: [UInt8], _ typed: [Int],
                       minimum: Int, confidence: Int) -> [Int: Int] {
        guard let start = row(bytes, feature), Int(bytes[start + 2]) == typed.count else { return [:] }
        let support = Int(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: start, as: UInt16.self)))
        var histogram = [Int](repeating: 0, count: 15 * typed.count)
        var mass = 255, position = start + 4
        for _ in 0..<Int(bytes[start + 3]) {
            let weight = Int(bytes[position])
            position += 1
            let accepted = typed.indices.allSatisfy { i in
                let code = Int(bytes[position + i])
                return (typed[i] & 8 == 0 || code & 8 != 0)
                    && (typed[i] & 7 == 0 || typed[i] & 7 == code & 7)
            }
            if accepted {
                for i in typed.indices { histogram[i * 15 + Int(bytes[position + i])] += weight }
            } else {
                mass -= weight
            }
            position += typed.count
        }
        guard mass * support >= minimum * 255 else { return [:] }
        var result: [Int: Int] = [:]
        for i in typed.indices {
            for code in 0..<15 where histogram[i * 15 + code] * 100 >= confidence * mass {
                result[i] = code
            }
        }
        return result
    }

    private static func merge(_ typed: [Scalar], _ original: [Scalar], _ predicted: Int?) -> [Scalar] {
        if typed.contains(dagger) || original.contains(dagger) { return typed.isEmpty ? original : typed }
        var code: Int
        if let predicted {
            code = predicted
        } else {
            if typed.isEmpty { return original }
            code = label(original)
            let locked = label(typed)
            if code & 7 != 0 && locked & 7 != 0 && code & 7 != locked & 7 { return typed }
            code |= locked
            if code == 15 { return typed }
        }
        var result = typed
        if code & 8 != 0 && !result.contains(shadda) { result.append(shadda) }
        if code & 7 != 0 {
            let mark = vowels[(code & 7) - 1]
            if !result.contains(mark) { result.append(mark) }
        }
        return result
    }

    /// Pass a single contiguous run. A keyboard baseline must itself be shaped without future text.
    func predict(_ words: [String], baseline: [String], leftOnly: Bool) -> [String] {
        guard words.count == baseline.count else { return words }
        let parsed = words.map { Token($0) }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [String] in
            words.indices.map { j in
                guard let token = parsed[j], let base = Token(baseline[j]),
                      token.letters == base.letters else { return words[j] }
                let prior = votes(bytes, [87] + token.utf8, token.codes, minimum: 8, confidence: 90)
                func neighbor(_ side: UInt8, _ other: Token, _ vowel: Int = 0) -> [Int: Int] {
                    var feature = [side] + token.utf8
                    feature.append(0)
                    feature += other.utf8
                    feature.append(UInt8(vowel))
                    return votes(bytes, feature, token.codes, minimum: 5, confidence: 82)
                }
                var strong: [Int: Int] = [:], left: [Int: Int] = [:], right: [Int: Int] = [:]
                if j > 0, let previous = parsed[j-1] {
                    left = neighbor(76, previous) // L
                    let vowel = previous.codes[0] & 7
                    if vowel != 0 { strong = neighbor(84, previous, vowel) } // T
                }
                if !leftOnly, j+1 < words.count, let next = parsed[j+1] {
                    right = neighbor(82, next) // R
                }
                let padded = Array("^^".unicodeScalars) + token.letters + Array("$$".unicodeScalars)
                var result = String.UnicodeScalarView()
                var previous = 0
                for i in token.letters.indices {
                    var code = strong[i] ?? left[i] ?? right[i] ?? prior[i]
                    if strong[i] == nil, let l = left[i], let r = right[i], l != r {
                        code = nil
                    } else if code == nil && i+1 < token.letters.count {
                        let window = String(String.UnicodeScalarView(padded[i..<(i+5)]))
                        let feature: [UInt8] = [67] + Array(window.utf8) + [UInt8(previous)]
                        code = votes(bytes, feature, [token.codes[i]], minimum: 32, confidence: 98)[0]
                    }
                    let cluster = Self.merge(token.raw[i], base.raw[i], code)
                    result.append(token.letters[i])
                    result.append(contentsOf: cluster)
                    previous = Self.label(cluster)
                }
                return String(result)
            }
        }
    }
}
