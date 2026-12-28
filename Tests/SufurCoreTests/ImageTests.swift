import Foundation
import Testing
@testable import SufurCore

/// Builds a small image with hdiutil from empty or tiny files.
func withImage(_ files: [String], _ flags: [String], patch: (inout Data) -> Void = { _ in },
                       _ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = dir.appendingPathComponent("src")
    for file in files {
        let url = source.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("test".utf8).write(to: url)
    }
    let iso = dir.appendingPathComponent("test.iso")
    _ = try Shell.run("/usr/bin/hdiutil", ["makehybrid", "-o", iso.path, source.path] + flags)
    var data = try Data(contentsOf: iso)
    patch(&data)
    try data.write(to: iso)
    try body(iso)
}

@Test func recognisesWindows() throws {
    try withImage(["bootmgr", "sources/install.wim", "efi/boot/bootx64.efi"],
                  ["-udf", "-udf-volume-name", "WIN"]) { url in
        let info = try ImageInspector.inspect(url)
        #expect(info.kind == .windows)
        #expect(info.installImageSize == 4)
        #expect(info.method == .fat32(splitInstallImage: false))
    }
}

@Test func recognisesHybridLinux() throws {
    try withImage(["casper/vmlinuz", "boot/grub/grub.cfg"],
                  ["-iso", "-iso-volume-name", "UBUNTU"], patch: { data in
        data[446 + 4] = 0x17
        data[446 + 12] = 1
        data[510] = 0x55
        data[511] = 0xAA
    }) { url in
        let info = try ImageInspector.inspect(url)
        #expect(info.kind == .linux)
        #expect(info.label == "UBUNTU")
        #expect(info.method == .raw)
    }
}

@Test func plainDataImageIsUnsupported() throws {
    try withImage(["notes.txt"], ["-iso"]) { url in
        let info = try ImageInspector.inspect(url)
        #expect(info.kind == .other)
        #expect(info.method == .unsupported)
    }
}

@Test func rejectsFilesThatAreNotImages() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString).iso")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(repeating: 0xFF, count: 200_000).write(to: url)
    #expect(throws: ImageError.self) { try ImageInspector.inspect(url) }
    try Data().write(to: url)
    #expect(throws: ImageError.empty) { try ImageInspector.inspect(url) }
}

@Test func splitsOnlyAboveFAT32Limit() {
    var info = ImageInfo(kind: .windows, label: "", size: 0, bootsBIOS: true, bootsUEFI: true,
                         isHybrid: false, installImageSize: ImageInfo.fat32Limit)
    #expect(info.method == .fat32(splitInstallImage: false))
    info.installImageSize! += 1
    #expect(info.method == .fat32(splitInstallImage: true))
}

@Test func readsAnImageTheUserAlreadyOpened() throws {
    try withImage(["bootmgr", "sources/install.wim"], ["-udf"]) { url in
        let mount = url.deletingLastPathComponent().appendingPathComponent("mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        _ = try Shell.run("/usr/bin/hdiutil", ["attach", url.path, "-readonly", "-nobrowse", "-noautoopen",
                                               "-mountpoint", mount.path])
        defer { _ = try? Shell.run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }
        #expect(try ImageInspector.inspect(url).kind == .windows)
        // Still open afterwards: Sufur only closes what it opened itself.
        #expect(FileManager.default.fileExists(atPath: mount.appendingPathComponent("bootmgr").path))
    }
}
