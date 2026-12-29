import Foundation

/// Minimal read-only ISO 9660 reader. Images are untrusted, so every read is bounds-checked.
final class ISO9660 {
    struct Entry { let name: String; let lba: UInt64; let size: UInt64; let isDirectory: Bool }

    static let sector: UInt64 = 2048
    let fileSize: UInt64
    private(set) var volumeLabel = ""
    private(set) var hasUDF = false
    /// The size the image gives for itself; 0 when it gives none.
    private(set) var declaredSize: UInt64 = 0
    private(set) var bootsBIOS = false
    private(set) var bootsUEFI = false
    private(set) var isHybrid = false
    private var root: Entry?
    private let handle: FileHandle

    var isValid: Bool { root != nil || hasUDF }

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        fileSize = try handle.seekToEnd()
        try parse()
    }

    deinit { try? handle.close() }

    /// Throws when the end of the image is missing, as after an interrupted download.
    /// Some tools count up to 150 sectors of padding that they do not write.
    func checkComplete() throws {
        guard fileSize + 150 * Self.sector >= declaredSize else {
            throw ImageError.truncated(expected: Int64(declaredSize), actual: Int64(fileSize))
        }
    }

    private func read(_ offset: UInt64, _ count: Int) throws -> [UInt8] {
        guard offset < fileSize else { return [] }
        try handle.seek(toOffset: offset)
        return [UInt8](try handle.read(upToCount: count) ?? Data())
    }

    private static func le32(_ b: [UInt8], _ i: Int) -> UInt64 {
        guard i + 4 <= b.count else { return 0 }
        return UInt64(b[i]) | UInt64(b[i+1]) << 8 | UInt64(b[i+2]) << 16 | UInt64(b[i+3]) << 24
    }

    private func parse() throws {
        let mbr = try read(0, 512)
        if mbr.count == 512, mbr[510] == 0x55, mbr[511] == 0xAA {
            // At least one partition entry with a type and a length, and no entry whose status
            // byte is invalid: other boot sectors carry the same signature.
            isHybrid = (0..<4).allSatisfy { mbr[446 + $0 * 16] & 0x7F == 0 } && (0..<4).contains { i in
                let p = 446 + i * 16
                return mbr[p + 4] != 0 && Self.le32(mbr, p + 12) != 0
            }
        }
        for i in UInt64(16)..<64 {
            let d = try read(i * Self.sector, Int(Self.sector))
            guard d.count == Int(Self.sector) else { break }
            let id = String(decoding: d[1..<6], as: UTF8.self)
            switch id {
            case "CD001":
                if d[0] == 1, root == nil {
                    volumeLabel = Self.text(d[40..<72])
                    root = Self.entry(d, at: 156)
                    declaredSize = Self.le32(d, 80) * (UInt64(d[128]) | UInt64(d[129]) << 8)
                } else if d[0] == 0, Self.text(d[7..<39]).hasPrefix("EL TORITO") {
                    try parseBootCatalog(lba: Self.le32(d, 71))
                }
            case "NSR02", "NSR03": hasUDF = true
            case "BEA01", "TEA01", "BOOT2": break
            default: return
            }
        }
    }

    private func parseBootCatalog(lba: UInt64) throws {
        let c = try read(lba * Self.sector, Int(Self.sector))
        guard c.count >= 64, c[0] == 1, c[30] == 0x55, c[31] == 0xAA else { return }
        func mark(_ platform: UInt8) {
            if platform == 0 { bootsBIOS = true }
            if platform == 0xEF { bootsUEFI = true }
        }
        if c[32] == 0x88 { mark(c[1]) }
        var i = 64
        while i + 32 <= c.count, c[i] == 0x90 || c[i] == 0x91 {
            mark(c[i + 1])
            let count = Int(c[i + 2]) | Int(c[i + 3]) << 8
            if c[i] == 0x91 { break }
            i += 32 * (1 + count)
        }
    }

    private static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func entry(_ b: [UInt8], at i: Int) -> Entry? {
        guard i + 33 < b.count else { return nil }
        let length = Int(b[i]), nameLength = Int(b[i + 32])
        guard length >= 34, i + length <= b.count, 33 + nameLength <= length else { return nil }
        var name = String(decoding: b[(i + 33)..<(i + 33 + nameLength)], as: UTF8.self)
        if let version = name.firstIndex(of: ";") { name = String(name[..<version]) }
        if name.hasSuffix(".") { name.removeLast() }
        return Entry(name: name.lowercased(), lba: le32(b, i + 2), size: le32(b, i + 10),
                     isDirectory: b[i + 25] & 2 != 0)
    }

    private func children(of directory: Entry) throws -> [Entry] {
        let bytes = try read(directory.lba * Self.sector, Int(min(directory.size, 1 << 20)))
        var result: [Entry] = []
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0 {   // records never cross a sector; skip to the next one
                i = (i / Int(Self.sector) + 1) * Int(Self.sector)
                continue
            }
            guard let item = Self.entry(bytes, at: i) else { break }
            if item.name != "\0" && item.name != "\u{1}" { result.append(item) }
            i += Int(bytes[i])
        }
        return result
    }

    func exists(_ path: String) -> Bool {
        guard var current = root else { return false }
        for part in path.lowercased().split(separator: "/") {
            guard current.isDirectory,
                  let next = (try? children(of: current))?.first(where: { $0.name == part })
            else { return false }
            current = next
        }
        return true
    }
}
