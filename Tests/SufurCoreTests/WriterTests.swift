import Foundation
import Testing
@testable import SufurCore

private let windowsFiles = ["bootmgr", "setup.exe", "sources/install.wim", "sources/boot.wim",
                            "efi/boot/bootx64.efi", "efi/microsoft/boot/bcd"]

/// Attaches a blank temporary virtual disk. Refuses to continue unless it really is virtual.
func withVirtualDisk(gigabytes: Int64 = 3, _ body: (String) throws -> Void) throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-\(UUID().uuidString).sparseimage")
    defer { try? FileManager.default.removeItem(at: file) }
    _ = try Shell.run("/usr/bin/hdiutil", ["create", "-size", "\(gigabytes)g", "-type", "SPARSE", "-layout", "NONE", file.path])
    let result = try Shell.plist("/usr/bin/hdiutil", ["attach", "-plist", "-nomount", file.path])
    let entities = try #require(result["system-entities"] as? [[String: Any]])
    let device = try #require(entities.first?["dev-entry"] as? String)
    let disk = (device as NSString).lastPathComponent
    defer { _ = try? Shell.run("/usr/bin/hdiutil", ["detach", "-force", device]) }
    let info = try Shell.plist(DriveScanner.diskutil, ["info", "-plist", disk])
    try #require(info["VirtualOrPhysical"] as? String == "Virtual")
    try #require(info["BusProtocol"] as? String == "Disk Image")
    try #require((info["Size"] as? NSNumber)?.int64Value == gigabytes << 30)
    try body(disk)
}

@Test(arguments: WriteOptions.PartitionScheme.allCases)
func writesWindowsToVirtualDisk(scheme: WriteOptions.PartitionScheme) throws {
    try withImage(windowsFiles, ["-udf", "-udf-volume-name", "WIN"]) { iso in
        try withVirtualDisk { disk in
            var options = WriteOptions()
            options.scheme = scheme
            options.volumeLabel = "SUFURTEST"
            options.bypassRequirements = true
            options.skipMicrosoftAccount = true
            var rechecked = false
            try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: options,
                                    splitter: nil, progress: { _, _, _ in }) { rechecked = true }
            #expect(rechecked)

            let target = try WindowsWriter.mountPoint(of: disk)
            for file in windowsFiles {
                #expect(try Data(contentsOf: target.appendingPathComponent(file)) == Data("test".utf8))
            }
            let answer = try XMLDocument(contentsOf: target.appendingPathComponent("autounattend.xml"))
            #expect(answer.stringValue?.contains("BypassTPMCheck") == true)
            #expect(answer.stringValue?.contains("BypassNRO") == true)
            let volume = try Shell.plist(DriveScanner.diskutil, ["info", "-plist", target.path])
            #expect(volume["VolumeName"] as? String == "SUFURTEST")
            #expect((volume["FilesystemName"] as? String)?.contains("FAT32") == true)
            let list = try Shell.plist(DriveScanner.diskutil, ["list", "-plist", disk])
            let entry = (list["AllDisksAndPartitions"] as? [[String: Any]])?.first
            #expect(entry?["Content"] as? String 
                    == (scheme == .gpt ? "GUID_partition_scheme" : "FDisk_partition_scheme"))
            // No EFI partition: Windows Setup would put the boot files of the new system there.
            let partitions = try #require(entry?["Partitions"] as? [[String: Any]])
            #expect(partitions.map { $0["Content"] as? String } 
                    == [scheme == .gpt ? "Microsoft Basic Data" : "DOS_FAT_32"])
        }
    }
}

/// Without a windowsPE pass the file must reach C:\Windows\Panther through $OEM$,
/// otherwise Windows Setup ignores it (seen on a real 26H2 installation).
@Test func accountOptionAloneGoesThroughOEMFolder() throws {
    try withImage(windowsFiles, ["-udf"]) { iso in
        try withVirtualDisk { disk in
            var options = WriteOptions()
            options.skipMicrosoftAccount = true
            try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: options,
                                    splitter: nil, progress: { _, _, _ in }) {}
            let target = try WindowsWriter.mountPoint(of: disk)
            let file = target.appendingPathComponent("sources/$OEM$/$$/Panther/unattend.xml")
            #expect(try String(contentsOf: file, encoding: .utf8).contains("BypassNRO"))
            #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("autounattend.xml").path))
        }
    }
}

@Test func canSkipVerification() throws {
    try withImage(windowsFiles, ["-udf"]) { iso in
        try withVirtualDisk { disk in
            var options = WriteOptions()
            options.verify = false
            var phases: [WritePhase] = []
            try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: options,
                                    splitter: nil, progress: { phase, _, _ in phases.append(phase) }) {}
            #expect(phases.contains(.copying) && !phases.contains(.verifying))
            _ = try Shell.run(DriveScanner.diskutil, ["mountDisk", disk])
            let target = try WindowsWriter.mountPoint(of: disk)
            #expect(try Data(contentsOf: target.appendingPathComponent("bootmgr")) == Data("test".utf8))
        }
    }
}

@Test func leavesDiskUntouchedWhenRefused() throws {
    struct Refused: Error {}
    try withImage(windowsFiles, ["-udf"]) { iso in
        try withVirtualDisk { disk in
            #expect(throws: Refused.self) {
                try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: WriteOptions(),
                                        splitter: nil, progress: { _, _, _ in }) { throw Refused() }
            }
            let list = try Shell.plist(DriveScanner.diskutil, ["list", "-plist", disk])
            let entry = (list["AllDisksAndPartitions"] as? [[String: Any]])?.first
            #expect((entry?["Partitions"] as? [Any] ?? []).isEmpty)
        }
    }
}

@Test func publicWriterRefusesADriveThatIsNotPresent() throws {
    let ghost = Drive(id: "disk9999", name: "Ghost", size: 64 << 30, bus: "USB", isRemovableMedia: true, volumes: [])
    try withImage(windowsFiles, ["-udf"]) { iso in
        #expect(throws: WriteError.driveChanged) {
            try WindowsWriter.write(image: iso, to: ghost, options: WriteOptions(), splitter: nil) { _, _, _ in }
        }
    }
}

@Test func planChecksTheImageFirst() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-plan-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    func add(_ path: String, size: UInt64 = 1) throws {
        let url = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: size)   // sparse: takes no real space
        try handle.close()
    }
    func plan(_ splitter: URL? = nil, bypass: Bool = false) throws -> WindowsWriter.Plan {
        var options = WriteOptions()
        options.bypassRequirements = bypass
        return try WindowsWriter.Plan(source: dir, options: options, splitter: splitter)
    }
    try add("setup.exe")
    #expect(throws: WriteError.notUEFIBootable) { try plan() }
    try add("efi/boot/bootaa64.efi")
    #expect(try plan().answerFile == nil)
    #expect(try plan(bypass: true).answerFile?.text.contains("arm64") == true)
    try add("autounattend.xml")
    #expect(throws: WriteError.hasAnswerFile) { try plan(bypass: true) }
    try add("sources/install.wim", size: 5 << 30)
    #expect(throws: WriteError.splitterMissing) { try plan() }
    #expect(try plan(URL(fileURLWithPath: "/usr/bin/true")).split?.size == 5 << 30)
    try add("sources/other.bin", size: 5 << 30)
    #expect(throws: WriteError.fileTooLarge("sources/other.bin")) {
        try plan(URL(fileURLWithPath: "/usr/bin/true"))
    }
}

@Test func comparesContents() throws {
    let dir = FileManager.default.temporaryDirectory
    let a = dir.appendingPathComponent("sufur-\(UUID().uuidString)"), b = dir.appendingPathComponent("sufur-\(UUID().uuidString)")
    defer { [a, b].forEach { try? FileManager.default.removeItem(at: $0) } }
    var data = Data(repeating: 7, count: 5 << 20)
    try data.write(to: a)
    try data.write(to: b)
    #expect(try WindowsWriter.sameContents(a, b))
    data[data.count - 1] = 8
    try data.write(to: b)
    #expect(try !WindowsWriter.sameContents(a, b))
    try data.dropLast().write(to: b)
    #expect(try !WindowsWriter.sameContents(a, b))
}

/// The tool that ships in the app; built by scripts/build-wimlib.sh.
let bundledWimlib: URL? = {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("build/wimlib/wimlib-imagex")
    return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
}()

/// Solid images cannot be split, so they are converted first, before the drive is touched.
@Test(.enabled(if: bundledWimlib != nil), arguments: ["install.wim", "install.esd"])
func convertsSolidImageBeforeErasing(name: String) throws {
    let wimlib = try #require(bundledWimlib)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-solid-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let content = dir.appendingPathComponent("content"), source = dir.appendingPathComponent("src")
    try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
    for file in ["setup.exe", "efi/boot/bootx64.efi", "sources/boot.wim"] {
        let url = source.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("test".utf8).write(to: url)
    }
    let payload = Data((0..<(2 << 20)).map { _ in UInt8.random(in: 0...255) })
    try payload.write(to: content.appendingPathComponent("payload"))
    let solid = source.appendingPathComponent("sources/\(name)"), plain = dir.appendingPathComponent("plain.wim")
    _ = try Shell.run(wimlib.path, ["capture", content.path, solid.path, "test", "--solid"])
    _ = try Shell.run(wimlib.path, ["capture", content.path, plain.path, "test", "--compress=LZX"])
    #expect(try WIMInfo.isSolid(solid))
    #expect(try !WIMInfo.isSolid(plain))
    #expect(throws: CommandError.self) {
        try Shell.run(wimlib.path, ["split", solid.path, dir.appendingPathComponent("x.swm").path, "3800"])
    }
    let iso = dir.appendingPathComponent("test.iso")
    _ = try Shell.run("/usr/bin/hdiutil", ["makehybrid", "-o", iso.path, source.path, "-udf"])

    try withVirtualDisk { disk in
        var phases: [WritePhase] = [], converted = false
        try WindowsWriter.write(image: iso, disk: disk, diskSize: 3 << 30, options: WriteOptions(),
                                splitter: wimlib, limit: 1 << 20,
                                progress: { phase, _, _ in if phases.last != phase { phases.append(phase) } }) {
            converted = phases.contains(.converting) && !phases.contains(.erasing)
        }
        #expect(converted)
        #expect(phases == [.preparing, .converting, .erasing, .copying, .splitting, .verifying])
        let target = try WindowsWriter.mountPoint(of: disk), out = dir.appendingPathComponent("out")
        _ = try Shell.run(wimlib.path, ["apply", target.appendingPathComponent("sources/install.swm").path, "1", out.path])
        #expect(try Data(contentsOf: out.appendingPathComponent("payload")) == payload)
        #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("sources/\(name)").path))
    }
}

/// A drive that is in use for a moment must not end the job; one that stays in use must.
@Test func waitsForABusyDrive() throws {
    let busy = CommandError(command: "diskutil", status: 1, message: "busy")
    var tries = 0
    try DriveScanner.retrying(pause: 0) { tries += 1; if tries < 3 { throw busy } }
    #expect(tries == 3)
    tries = 0
    #expect(throws: CommandError.self) { try DriveScanner.retrying(pause: 0) { tries += 1; throw busy } }
    #expect(tries == 5)
}

@Test func reportsWhenADriveCannotBeReleased() throws {
    try withVirtualDisk(gigabytes: 1) { disk in
        _ = try Shell.run(DriveScanner.diskutil, ["eraseDisk", "FAT32", "BUSY", "MBR", disk])
        let file = try WindowsWriter.mountPoint(of: disk).appendingPathComponent("open")
        try Data("x".utf8).write(to: file)
        let handle = try FileHandle(forReadingFrom: file)
        #expect(throws: WriteError.driveBusy) { try DriveScanner.release(disk, pause: 0) }
        #expect(!DriveScanner.eject(disk, pause: 0))
        try handle.close()
        try DriveScanner.release(disk)
        #expect(DriveScanner.eject(disk))
    }
}

@Test func refusesToConvertWithoutEnoughSpace() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sufur-space-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let huge = dir.appendingPathComponent("install.wim")
    try Data().write(to: huge)
    let handle = try FileHandle(forWritingTo: huge)
    try handle.truncate(atOffset: 1 << 50)   // sparse: takes no real space
    try handle.close()
    #expect(throws: WriteError.notEnoughSpace(2 << 50)) {
        _ = try WindowsWriter.convert(huge, to: dir.appendingPathComponent("out.wim"),
                                      splitter: URL(fileURLWithPath: "/usr/bin/true")) { _, _, _ in }
    }
}

/// Opt-in, slow: SUFUR_TEST_ISO=/path/to/windows.iso swift test --filter writesRealWindowsImage
@Test(.enabled(if: ProcessInfo.processInfo.environment["SUFUR_TEST_ISO"] != nil))
func writesRealWindowsImage() throws {
    let iso = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SUFUR_TEST_ISO"]))
    let splitter = try #require(bundledWimlib)
    let info = try ImageInspector.inspect(iso)
    print("REAL \(info)")
    #expect(info.kind == .windows)
    try withVirtualDisk(gigabytes: 16) { disk in
        var options = WriteOptions()
        options.volumeLabel = info.label
        options.bypassRequirements = true
        let start = Date()
        var last: WritePhase?, steps = Set<Int64>()
        try WindowsWriter.write(image: iso, disk: disk, diskSize: 16 << 30, options: options, splitter: splitter,
                                progress: { phase, done, total in
            if phase != last { print("REAL \(Int(Date().timeIntervalSince(start)))s \(phase)"); last = phase }
            if phase == .verifying { steps.insert(done * 100 / total) }
        }) {}
        print("REAL verify progress steps \(steps.count), last \(steps.max() ?? 0)%")
        print("REAL \(Int(Date().timeIntervalSince(start)))s finished")
        let target = try WindowsWriter.mountPoint(of: disk)
        let sources = target.appendingPathComponent("sources")
        for name in try FileManager.default.contentsOfDirectory(atPath: sources.path) where name.hasPrefix("install") {
            let size = try FileManager.default.attributesOfItem(atPath: sources.appendingPathComponent(name).path)[.size] as? NSNumber
            print("REAL \(name) \(size ?? 0)")
            #expect((size?.int64Value ?? .max) <= ImageInfo.fat32Limit)
        }
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("efi/boot/bootx64.efi").path))
    }
}
