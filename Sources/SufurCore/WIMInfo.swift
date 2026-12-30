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
              let text = String(data: data, encoding: .utf16)
        else { return nil }
        return EditionList.parse(text)
    }
}

/// Reads the edition list. The image is untrusted, and a document type could make the parser read
/// other files or use up the memory, so a list that has one is refused. Windows never writes one.
private final class EditionList: NSObject, XMLParserDelegate {
    private static let maximumDepth = 32, maximumEditions = 200, maximumLength = 500

    private var path: [String] = []
    private var text = ""
    private var names: [String] = [], types: [String] = []

    static func parse(_ xml: String) -> WIMInfo.Contents? {
        var xml = xml[...]
        // The text is passed on as UTF-8, so a declaration that names another encoding has to go.
        if let start = xml.firstIndex(where: { !$0.isWhitespace }), xml[start...].hasPrefix("<?xml") {
            guard let end = xml.range(of: "?>") else { return nil }
            xml = xml[end.upperBound...]
        }
        guard !xml.contains("<!DOCTYPE") else { return nil }
        let list = EditionList(), parser = XMLParser(data: Data(xml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = list
        guard parser.parse() else { return nil }
        return WIMInfo.Contents(names: list.names,
                                isServer: !list.types.isEmpty && list.types.allSatisfy { $0.hasPrefix("Server") })
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        path.append(name)
        text = ""
        if path.count > Self.maximumDepth { parser.abortParsing() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if text.count < Self.maximumLength { text += string.prefix(Self.maximumLength) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch path {
        case ["WIM", "IMAGE", "NAME"]: names.append(text)
        case ["WIM", "IMAGE", "WINDOWS", "INSTALLATIONTYPE"]: types.append(text)
        default: break
        }
        path.removeLast()
        text = ""
        if names.count > Self.maximumEditions { parser.abortParsing() }
    }
}
