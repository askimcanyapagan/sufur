import Foundation
import Testing
@testable import SufurCore

/// Opt-in, slow. Writes a real image the way the app does and keeps the disk so it can be booted:
/// SUFUR_BOOT_ISO=/path/to.iso SUFUR_BOOT_DISK=/path/to/new.dmg swift test --filter writesBootableDisk
/// SUFUR_BOOT_BYPASS=1 and SUFUR_BOOT_ACCOUNT=1 turn on the two Windows options, SUFUR_BOOT_GPT=1 selects GPT,
/// SUFUR_BOOT_LEGACY=1 adds the legacy boot code,
/// SUFUR_BOOT_GIGABYTES=250 sets the size of the disk (the file is sparse).
@Test(.enabled(if: ProcessInfo.processInfo.environment["SUFUR_BOOT_ISO"] != nil))
func writesBootableDisk() throws {
    let environment = ProcessInfo.processInfo.environment
    let iso = URL(fileURLWithPath: try #require(environment["SUFUR_BOOT_ISO"]))
    let file = URL(fileURLWithPath: try #require(environment["SUFUR_BOOT_DISK"]))
    let info = try ImageInspector.inspect(iso)
    print("REAL \(info)")
    #expect(info.method != .unsupported)

    // Plain, uncompressed disk image; hdiutil refuses to replace an existing file.
    let size = (environment["SUFUR_BOOT_GIGABYTES"].flatMap { Int64($0) } ?? (info.size >> 30 + 2)) << 30
    _ = try Shell.run("/usr/bin/hdiutil", ["create", "-sectors", "\(size / 512)", "-type", "UDIF", "-layout", "NONE", file.path])
    let result = try Shell.plist("/usr/bin/hdiutil", ["attach", "-plist", "-nomount", file.path])
    let entities = try #require(result["system-entities"] as? [[String: Any]])
    let device = try #require(entities.first?["dev-entry"] as? String)
    defer { _ = try? Shell.run("/usr/bin/hdiutil", ["detach", "-force", device]) }
    let disk = (device as NSString).lastPathComponent
    let properties = try Shell.plist(DriveScanner.diskutil, ["info", "-plist", disk])
    try #require(properties["VirtualOrPhysical"] as? String == "Virtual")
    try #require(properties["BusProtocol"] as? String == "Disk Image")

    if info.method == .raw {
        try RawWriter.write(image: iso, disk: disk, diskSize: size, verify: true, progress: { _, _, _ in }) {}
    } else {
        var options = WriteOptions()
        options.volumeLabel = info.label
        if environment["SUFUR_BOOT_GPT"] != nil { options.scheme = .gpt }
        if environment["SUFUR_BOOT_LEGACY"] != nil { options.legacyBoot = true }
        options.bypassRequirements = environment["SUFUR_BOOT_BYPASS"] != nil
        options.skipMicrosoftAccount = environment["SUFUR_BOOT_ACCOUNT"] != nil
        try WindowsWriter.write(image: iso, disk: disk, diskSize: size, options: options,
                                splitter: bundledWimlib, progress: { _, _, _ in }) {}
    }
}
