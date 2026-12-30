import Foundation
import Testing
@testable import SufurCore

/// An image of an odd size with varied contents and a valid partition table.
private func withRawImage(_ size: Int, _ body: (URL, Data) throws -> Void) throws {
    var data = Data(count: size)
    data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, size) }
    for entry in 0..<4 { data[446 + entry * 16] = 0 }
    data[446 + 4] = 0x17; data[446 + 12] = 1; data[510] = 0x55; data[511] = 0xAA
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString).img")
    defer { try? FileManager.default.removeItem(at: url) }
    try data.write(to: url)
    try body(url, data)
}

private func contents(of disk: String, at offset: UInt64, count: Int) throws -> Data {
    let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/r\(disk)"))
    defer { try? handle.close() }
    try handle.seek(toOffset: offset)
    return try #require(try handle.read(upToCount: count))
}

@Test func writesRawImageByteForByte() throws {
    try withRawImage(9_000_123) { image, data in
        let info = try ImageInspector.inspect(image)
        #expect(info.method == .raw)
        try withVirtualDisk(gigabytes: 1) { disk in
            // An old GPT, whose second copy at the end of the disk has to go.
            _ = try Shell.run(DriveScanner.diskutil, ["eraseDisk", "FAT32", "OLD", "GPT", disk])
            let last = UInt64(1 << 30) - 512
            let oldCopy = try contents(of: disk, at: last, count: 512)
            #expect(oldCopy.prefix(8) == Data("EFI PART".utf8))
            var checks = 0, phases: [WritePhase] = []
            try RawWriter.write(image: image, disk: disk, diskSize: 1 << 30, verify: true,
                                progress: { phase, _, _ in if phases.last != phase { phases.append(phase) } }) { checks += 1 }
            #expect(checks == 2)
            #expect(phases == [.preparing, .copying, .verifying])
            let written = try contents(of: disk, at: 0, count: 9_003_008)
            #expect(written.prefix(data.count) == data)
            let end = try contents(of: disk, at: last, count: 512)
            #expect(end == Data(count: 512))
        }
    }
}

@Test func rawWriterLeavesDiskUntouchedWhenRefused() throws {
    struct Refused: Error {}
    try withRawImage(5_000_000) { image, _ in
        try withVirtualDisk(gigabytes: 1) { disk in
            #expect(throws: WriteError.driveTooSmall) {
                try RawWriter.write(image: image, disk: disk, diskSize: 4_000_000, verify: true,
                                    progress: { _, _, _ in }) {}
            }
            // Refusing only at the second check, after the password prompt, must work too.
            for allowed in 0...1 {
                var checks = 0
                #expect(throws: Refused.self) {
                    try RawWriter.write(image: image, disk: disk, diskSize: 1 << 30, verify: true,
                                        progress: { _, _, _ in }) {
                        if checks == allowed { throw Refused() }
                        checks += 1
                    }
                }
            }
            let start = try contents(of: disk, at: 0, count: 1 << 20)
            #expect(start == Data(count: 1 << 20))
        }
    }
}

@Test func receivesTheDescriptorFromTheHelper() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("device"), helper = dir.appendingPathComponent("helper")
    try Data("before".utf8).write(to: file)
    // Stands in for authopen, which would show a password prompt.
    try Data("""
        #!/usr/bin/python3
        import os, socket, sys
        assert sys.argv[1:4] == ["-stdoutpipe", "-o", "2"]
        s = socket.socket(fileno=1)
        socket.send_fds(s, [b"x"], [os.open(sys.argv[4], os.O_RDWR)])
        s.detach()
        """.utf8).write(to: helper)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
    let descriptor = try DeviceAccess.openWithHelper(file.path, helper: helper.path)
    let count = pwrite(descriptor, "AFTER!", 6, 0)
    #expect(count == 6)
    close(descriptor)
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(text == "AFTER!")
    // The user pressed Cancel: the helper quits without sending anything.
    #expect(throws: WriteError.accessDenied) {
        _ = try DeviceAccess.openWithHelper(file.path, helper: "/usr/bin/false")
    }
}

private let esxiFiles = ["BOOT.CFG", "MBOOT.C32", "ISOLINUX.BIN", "ISOLINUX.CFG", "B.B00", "S.V00", "IMGDB.TGZ",
                         "EFI/BOOT/BOOTX64.EFI", "EFI/BOOT/BOOT.CFG"]

@Test func recognisesAndWritesESXi() throws {
    try withImage(esxiFiles, ["-iso", "-iso-volume-name", "ESXI-8"]) { iso in
        let info = try ImageInspector.inspect(iso)
        #expect(info.kind == .esxi)
        #expect(info.method == .fat32(splitInstallImage: false))
        try withVirtualDisk { disk in
            var options = WriteOptions()
            options.volumeLabel = info.label
            try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: options,
                                    splitter: nil, progress: { _, _, _ in }) {}
            let target = try WindowsWriter.mountPoint(of: disk)
            for file in esxiFiles {
                let copy = try Data(contentsOf: target.appendingPathComponent(file))
                #expect(copy == Data("test".utf8))
            }
        }
    }
}

@Test func findsMissingESXiModules() throws {
    let config = "bootstate=0\ntitle=Loading ESXi installer\nprefix=\nkernel=/b.b00\nkernelopt=runweasel cdromBoot\n"
        + "modules=/jumpstrt.gz --- /useropts.gz --- /s.v00 -x --- /imgdb.tgz\nbuild=8\n"
    #expect(WindowsWriter.bootModules(config) == ["b.b00", "jumpstrt.gz", "useropts.gz", "s.v00", "imgdb.tgz"])
    #expect(WindowsWriter.bootModules("prefix=esx\nkernel=b.b00\nmodules=S.V00") == ["esx/b.b00", "esx/s.v00"])
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("EFI/BOOT"), withIntermediateDirectories: true)
    try Data(config.utf8).write(to: dir.appendingPathComponent("EFI/BOOT/BOOT.CFG"))
    for name in ["EFI/BOOT/BOOTX64.EFI", "B.B00", "JUMPSTRT.GZ", "USEROPTS.GZ", "S.V00"] {
        try Data("x".utf8).write(to: dir.appendingPathComponent(name))
    }
    func plan() throws { _ = try WindowsWriter.Plan(source: dir, options: WriteOptions(), splitter: nil) }
    #expect(throws: WriteError.incompleteImage("imgdb.tgz")) { try plan() }
    try Data("x".utf8).write(to: dir.appendingPathComponent("IMGDB.TGZ"))
    try plan()
}

@Test(arguments: [("Server Core", "Server", true), ("Client", "Client", false), ("Server", "Client", false)])
func recognisesWindowsServer(first: String, second: String, server: Bool) throws {
    let xml = "<WIM><IMAGE INDEX=\"1\"><NAME>One</NAME><WINDOWS><INSTALLATIONTYPE>\(first)</INSTALLATIONTYPE></WINDOWS></IMAGE>"
        + "<IMAGE INDEX=\"2\"><NAME>Two</NAME><WINDOWS><INSTALLATIONTYPE>\(second)</INSTALLATIONTYPE></WINDOWS></IMAGE></WIM>"
    let url = try wimFile(xml)
    defer { try? FileManager.default.removeItem(at: url) }
    let contents = try #require(WIMInfo.read(url))
    #expect(contents.names == ["One", "Two"])
    #expect(contents.isServer == server)
    try Data(repeating: 0xFF, count: 300).write(to: url)
    #expect(WIMInfo.read(url) == nil)
}

/// A Windows image that holds nothing but its edition list.
private func wimFile(_ xml: String) throws -> URL {
    let body = Data([0xFF, 0xFE]) + xml.data(using: .utf16LittleEndian)!
    var wim = Data("MSWIM\0\0\0".utf8) + Data(count: 200)
    for i in 0..<7 { wim[72 + i] = UInt8(body.count >> (8 * i) & 255) }
    wim[80] = 208
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString).wim")
    try (wim + body).write(to: url)
    return url
}

@Test func editionListCannotReadFilesFromTheMac() throws {
    let secret = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString).txt")
    defer { try? FileManager.default.removeItem(at: secret) }
    try Data("SECRET".utf8).write(to: secret)
    let list = "<!DOCTYPE WIM [<!ENTITY x SYSTEM \"\(secret.absoluteString)\">]><WIM><IMAGE><NAME>A&x;</NAME></IMAGE></WIM>"
    // UTF-7 would hide the document type from a search for it.
    let hidden = "<?xml version=\"1.0\" encoding=\"UTF-7\"?>" + list.replacingOccurrences(of: "<!", with: "+ADwAIQ-")
    for xml in [list, "<?xml version=\"1.0\"?>" + list, hidden] {
        let url = try wimFile(xml)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(WIMInfo.read(url) == nil)
    }
}

@Test func editionListCannotExhaustMemory() throws {
    var xml = "<!DOCTYPE WIM [<!ENTITY a0 \"aaaaaaaaaa\">"
    for i in 1...6 { xml += "<!ENTITY a\(i) \"\(String(repeating: "&a\(i - 1);", count: 10))\">" }
    let url = try wimFile(xml + "]><WIM><IMAGE><NAME>&a6;</NAME></IMAGE></WIM>")
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(WIMInfo.read(url) == nil)
}

@Test func editionListCannotCrashWithDeepNesting() throws {
    let url = try wimFile(String(repeating: "<A>", count: 200_000) + String(repeating: "</A>", count: 200_000))
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(WIMInfo.read(url) == nil)
}

@Test func editionListKeepsSpecialCharacters() throws {
    let url = try wimFile("<?xml version=\"1.0\" encoding=\"UTF-16\"?><WIM><NAME>not an edition</NAME><IMAGE><NAME>Ev &amp; Iş</NAME>"
        + "<WINDOWS><NAME>nor this</NAME></WINDOWS></IMAGE></WIM>")
    defer { try? FileManager.default.removeItem(at: url) }
    let contents = try #require(WIMInfo.read(url))
    #expect(contents.names == ["Ev & Iş"])
    #expect(!contents.isServer)
}
