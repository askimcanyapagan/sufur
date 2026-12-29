import Foundation

/// Reads the edition list from the header of an install.wim or install.esd.
enum WIMInfo {
    struct Contents { var names: [String]; var isServer: Bool }

    /// Solid images ("ESD" compression) cannot be split. They carry their own format version, 0xE00.
    static func isSolid(_ url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 16) ?? Data()
        return header == Data("MSWIM\0\0\0".utf8) + header.dropFirst(8).prefix(4) + Data([0x00, 0x0E, 0, 0])
    }

    static func read(_ url: URL) -> Contents? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 208), header.count == 208,
              header.prefix(8) == Data("MSWIM\0\0\0".utf8) else { return nil }
        func number(_ at: Int, _ count: Int) -> UInt64 {
            (0..<count).reduce(0) { $0 | UInt64(header[at + $1]) << (8 * UInt64($1)) }
        }
        // XML resource: 7-byte size, flags, 8-byte offset. The XML is stored uncompressed.
        let size = number(72, 7), offset = number(80, 8)
        guard size > 0, size < 16 << 20, (try? handle.seek(toOffset: offset)) != nil,
              let data = try? handle.read(upToCount: Int(size)), data.count == Int(size),
              let text = String(data: data, encoding: .utf16), let xml = try? XMLDocument(xmlString: text)
        else { return nil }
        func values(_ path: String) -> [String] {
            ((try? xml.nodes(forXPath: path)) ?? []).compactMap(\.stringValue)
        }
        let types = values("/WIM/IMAGE/WINDOWS/INSTALLATIONTYPE")
        return Contents(names: values("/WIM/IMAGE/NAME"),
                        isServer: !types.isEmpty && types.allSatisfy { $0.hasPrefix("Server") })
    }
}
