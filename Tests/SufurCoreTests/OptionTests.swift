import Foundation
import Testing
@testable import SufurCore

@Test func makesValidFATLabels() {
    #expect(WriteOptions.fatLabel("CCCOMA_X64FRE_TR-TR_DV9") == "CCCOMA_X64F")
    #expect(WriteOptions.fatLabel("ışık çğ.*") == "ISIK CG")
    #expect(WriteOptions.fatLabel("") == "")
}

@Test func hashesFiles() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("abc".utf8).write(to: url)
    #expect(try Checksum.sha256(url) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}
