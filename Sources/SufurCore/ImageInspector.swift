import Foundation

public struct ImageInfo: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case windows, linux, esxi, other }
    public enum WriteMethod: Equatable, Sendable {
        case raw                         // byte-for-byte copy
        case fat32(splitInstallImage: Bool)
        case unsupported
    }

    public var kind: Kind
    public var label: String
    public var size: Int64
    public var bootsBIOS: Bool
    public var bootsUEFI: Bool
    public var isHybrid: Bool
    /// Size of sources/install.wim or install.esd in a Windows image.
    public var installImageSize: Int64?

    /// Edition names inside a Windows image.
    public var editions: [String] = []
    public var isWindowsServer = false

    /// FAT32 cannot hold a file of 4 GiB or more.
    public static let fat32Limit: Int64 = 4_294_967_295

    public var method: WriteMethod {
        if kind == .windows {
            return .fat32(splitInstallImage: (installImageSize ?? 0) > Self.fat32Limit)
        }
        // ESXi images are not hybrid: they boot from a FAT32 drive holding the same files.
        if kind == .esxi { return .fat32(splitInstallImage: false) }
        return isHybrid ? .raw : .unsupported
    }
}

public enum ImageError: Error, Equatable { case notAnImage, empty, truncated(expected: Int64, actual: Int64) }

public enum ImageInspector {
    /// Identifies an image. Never modifies it. Blocking: call off the main thread.
    public static func inspect(_ url: URL) throws -> ImageInfo {
        let iso = try ISO9660(url: url)
        // Browsers leave an empty placeholder while a download is running.
        guard iso.fileSize > 0 else { throw ImageError.empty }
        // Some systems ship a plain disk image instead of an ISO.
        guard iso.isValid || iso.isHybrid else { throw ImageError.notAnImage }
        try iso.checkComplete()
        var info = ImageInfo(kind: .other, label: iso.volumeLabel, size: Int64(iso.fileSize),
                             bootsBIOS: iso.bootsBIOS, bootsUEFI: iso.bootsUEFI,
                             isHybrid: iso.isHybrid, installImageSize: nil)

        let linuxMarkers = ["casper", "live", "liveos", "isolinux", "syslinux", "arch",
                            "install.amd", "install.a64", "boot/grub", "images/pxeboot", "boot/x86_64"]
        if iso.exists("boot.cfg"), iso.exists("efi/boot/boot.cfg"), iso.exists("mboot.c32") || iso.exists("imgdb.tgz") {
            info.kind = .esxi
        } else if linuxMarkers.contains(where: iso.exists) {
            info.kind = .linux
        } else if iso.hasUDF || iso.exists("sources") {
            // Windows keeps its files in UDF, which macOS can read once the image is mounted.
            try withMounted(url) { root in
                let files = FileManager.default
                guard files.fileExists(atPath: root.appendingPathComponent("bootmgr").path)
                   || files.fileExists(atPath: root.appendingPathComponent("efi/microsoft").path)
                else { return }
                for name in ["install.wim", "install.esd", "install.swm"] {
                    let path = root.appendingPathComponent("sources/\(name)").path
                    if let size = try? files.attributesOfItem(atPath: path)[.size] as? NSNumber {
                        info.kind = .windows
                        info.installImageSize = size.int64Value
                        if let contents = WIMInfo.read(URL(fileURLWithPath: path)) {
                            info.editions = contents.names
                            info.isWindowsServer = contents.isServer
                        }
                        return
                    }
                }
            }
        }
        return info
    }

    static func existingMount(of url: URL) throws -> URL? {
        let info = try Shell.plist("/usr/bin/hdiutil", ["info", "-plist"])
        let wanted = url.resolvingSymlinksInPath().path
        for image in info["images"] as? [[String: Any]] ?? [] {
            guard let path = image["image-path"] as? String,
                  URL(fileURLWithPath: path).resolvingSymlinksInPath().path == wanted else { continue }
            let entities = image["system-entities"] as? [[String: Any]] ?? []
            if let mount = entities.compactMap({ $0["mount-point"] as? String }).first {
                return URL(fileURLWithPath: mount)
            }
        }
        return nil
    }

    static func withMounted(_ url: URL, _ body: (URL) throws -> Void) throws {
        let hdiutil = "/usr/bin/hdiutil"
        // An image can be attached only once. If the user already has it open, read it there
        // and leave it open.
        if let existing = try existingMount(of: url) { return try body(existing) }
        let mountPoint = FileManager.default.temporaryDirectory
            .appendingPathComponent("sufur-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        // rmdir only removes an empty directory, so a stuck mount is never touched.
        defer { rmdir(mountPoint.path) }
        _ = try Shell.run(hdiutil, ["attach", url.path, "-readonly", "-nobrowse", "-noautoopen",
                                    "-mountpoint", mountPoint.path])
        defer {
            if (try? Shell.run(hdiutil, ["detach", mountPoint.path])) == nil {
                _ = try? Shell.run(hdiutil, ["detach", "-force", mountPoint.path])
            }
        }
        try body(mountPoint)
    }
}
