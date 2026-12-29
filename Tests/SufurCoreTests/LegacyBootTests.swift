import Foundation
import Testing
@testable import SufurCore

private let files = ["bootmgr", "setup.exe", "sources/install.wim", "sources/boot.wim", "boot/bcd",
                     "efi/boot/bootx64.efi", "efi/microsoft/boot/bcd"]

private func raw(_ disk: String, _ sector: UInt64, _ count: Int) throws -> Data {
    let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/r\(disk)"))
    defer { try? handle.close() }
    try handle.seek(toOffset: sector * 512)
    return try handle.read(upToCount: count * 512) ?? Data()
}

@Test func writesLegacyBootCode() throws {
    try withImage(files, ["-udf", "-udf-volume-name", "WIN"]) { iso in
        try withVirtualDisk { disk in
            var options = WriteOptions()
            options.legacyBoot = true
            options.volumeLabel = "LEGACY"
            var asked = false
            try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: options,
                                    splitter: nil, progress: { _, _, _ in }, sameDrive: { asked = true }) {}
            #expect(asked)
            let target = try WindowsWriter.mountPoint(of: disk)
            for file in files {
                #expect(try Data(contentsOf: target.appendingPathComponent(file)) == Data("test".utf8))
            }
            let table = try raw(disk, 0, 1)
            let start = try LegacyBoot.firstSector(ofPartitionIn: table)
            #expect(table.prefix(440) == BootCode.mbr)
            #expect(table[446] == 0x80)
            #expect(table.subdata(in: 440..<444) != Data(count: 4))
            let area = try raw(disk, UInt64(start), 16)
            #expect(area.subdata(in: 0x5A..<0x5A + 420) == BootCode.vbr)
            #expect(area.subdata(in: 12 * 512..<16 * 512) == BootCode.stage2)
            #expect(area.subdata(in: 0..<512) == area.subdata(in: 6 * 512..<7 * 512))
            _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk])
            _ = try Shell.run("/sbin/fsck_msdos", ["-n", "/dev/r\(disk)s1"])
        }
    }
}

@Test func refusesLegacyBootWithoutBIOSFiles() throws {
    try withImage(files.filter { $0 != "bootmgr" }, ["-udf"]) { iso in
        var options = WriteOptions()
        options.legacyBoot = true
        var reached = false
        #expect(throws: WriteError.notBIOSBootable) {
            try WindowsWriter.write(image: iso, disk: "none", diskSize: 3 << 30, options: options,
                                    splitter: nil, progress: { _, _, _ in }) { reached = true }
        }
        #expect(!reached)
    }
}

@Test func legacyBootAndGPTExcludeEachOther() {
    var options = WriteOptions()
    options.scheme = .gpt
    options.legacyBoot = true
    #expect(options.scheme == .mbr && options.legacyBoot)
    options.scheme = .gpt
    #expect(options.scheme == .gpt && !options.legacyBoot)
}

@Test func leavesUnexpectedLayoutsAlone() throws {
    #expect(throws: WriteError.legacyBootFailed) { try LegacyBoot.masterRecord(Data(count: 4096)) }
    #expect(throws: WriteError.legacyBootFailed) { try LegacyBoot.partition(Data(count: 8192), startingAt: 2048) }
    try withVirtualDisk { disk in
        _ = try Shell.run(DriveScanner.diskutil, ["eraseDisk", "FAT32", "GPT", "GPT", disk])
        _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk])
        let before = try raw(disk, 0, 34)
        #expect(throws: WriteError.legacyBootFailed) { try LegacyBoot.install(on: disk) {} }
        #expect(try raw(disk, 0, 34) == before)
    }
}

/// The drive was swapped while the password prompt was up.
@Test func swappedDriveKeepsItsBootSector() throws {
    try withVirtualDisk { disk in
        _ = try Shell.run(DriveScanner.diskutil, ["eraseDisk", "FAT32", "OTHER", "MBR", disk])
        _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk])
        let before = try raw(disk, 0, 1)
        #expect(throws: WriteError.driveChanged) {
            try LegacyBoot.install(on: disk) { throw WriteError.driveChanged }
        }
        #expect(try raw(disk, 0, 1) == before)
    }
}
