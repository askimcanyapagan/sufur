import Foundation

public enum WriteError: Error, Equatable {
    case notUEFIBootable
    case fileTooLarge(String)
    case splitterMissing
    case driveTooSmall
    /// Bytes needed on the Mac to convert a solid image.
    case notEnoughSpace(Int64)
    case driveChanged
    case driveBusy
    case hasAnswerFile
    case volumeNotMounted
    /// The EFI partition that macOS adds to a GPT drive could not be removed.
    case extraPartition
    case notBIOSBootable
    /// The drive was already erased when its legacy boot code could not be written.
    case legacyBootFailed
    case verificationFailed(String)
    case accessDenied
    case incompleteImage(String)
}

public enum WritePhase: Sendable { case preparing, converting, erasing, copying, splitting, verifying }

/// Creates a UEFI-bootable FAT32 installer by copying files, for Windows and ESXi. Blocking: call off the main thread.
public enum WindowsWriter {
    /// Phase, bytes done, bytes in total. Copying and splitting share one count.
    public typealias Progress = (WritePhase, Int64, Int64) -> Void

    /// Erases `drive` and writes the image to it.
    /// The drive must still look exactly as it did when the user confirmed it.
    /// Returns whether the drive could be ejected at the end.
    public static func write(image: URL, to drive: Drive, options: WriteOptions,
                             splitter: URL?, progress: Progress) throws -> Bool {
        try write(image: image, disk: drive.id, diskSize: drive.size, options: options,
                  splitter: splitter, progress: progress, sameDrive: {
            // Volumes differ now: the drive was just erased.
            let present = try DriveScanner.scan(includeHardDrives: !drive.isRemovableMedia)
            guard present.contains(where: drive.isSameDevice) else { throw WriteError.legacyBootFailed }
        }) {
            func present() throws -> [Drive] { try DriveScanner.scan(includeHardDrives: !drive.isRemovableMedia) }
            guard try present().contains(drive) else { throw WriteError.driveChanged }
            // Waiting for a busy drive takes time, so look once more right before erasing.
            try DriveScanner.release(drive.id)
            guard try present().contains(where: drive.isSameDevice) else { throw WriteError.driveChanged }
        }
        return DriveScanner.eject(drive.id)
    }

    /// `recheck` runs immediately before the disk is erased and throws to prevent it.
    static func write(image: URL, disk: String, diskSize: Int64, options: WriteOptions,
                      splitter: URL?, limit: Int64 = ImageInfo.fat32Limit,
                      progress: Progress, sameDrive: () throws -> Void = {},
                      recheck: () throws -> Void) throws {
        progress(.preparing, 0, 0)
        try ISO9660(url: image).checkComplete()
        try ImageInspector.withMounted(image) { source in
            // Everything that can be refused is refused here, while the disk is untouched.
            var plan = try Plan(source: source, options: options, splitter: splitter, limit: limit)
            guard plan.totalSize + 300_000_000 < diskSize else { throw WriteError.driveTooSmall }
            let scratch = FileManager.default.temporaryDirectory
                .appendingPathComponent("sufur-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: scratch) }
            if let split = plan.split, let splitter, try WIMInfo.isSolid(split.source) {
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
                let converted = scratch.appendingPathComponent("install.wim")
                plan.split?.size = try convert(split.source, to: converted, splitter: splitter, progress: progress)
                plan.split?.source = converted
                guard plan.totalSize + 300_000_000 < diskSize else { throw WriteError.driveTooSmall }
            }
            try Task.checkCancellation()
            try recheck()

            progress(.erasing, 0, 0)
            let label = WriteOptions.fatLabel(options.volumeLabel).trimmingCharacters(in: .whitespaces)
            _ = try Shell.run(DriveScanner.diskutil,
                              ["eraseDisk", "FAT32", label.isEmpty ? "WINDOWS" : label,
                               options.scheme.rawValue, disk])
            try removeEFIPartition(from: disk)
            if options.legacyBoot {
                // Before copying, so that the password is asked for at the start and not minutes later.
                try DriveScanner.retrying { _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk]) }
                do { try LegacyBoot.install(on: disk, recheck: sameDrive) } catch { throw WriteError.legacyBootFailed }
                try DriveScanner.retrying { _ = try Shell.run(DriveScanner.diskutil, ["mountDisk", disk]) }
            }
            var target = try mountPoint(of: disk)
            try copy(plan, from: source, to: target, splitter: splitter, progress: progress)
            // Unmounting writes out everything still in memory and empties the cache, so that
            // verification really reads the drive.
            try DriveScanner.retrying { _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk]) }
            guard options.verify else { return }
            try DriveScanner.retrying { _ = try Shell.run(DriveScanner.diskutil, ["mountDisk", disk]) }
            target = try mountPoint(of: disk)
            try verify(plan, from: source, on: target, splitter: splitter, progress: progress)
        }
    }

    struct Plan {
        var directories: [String] = []
        var files: [(path: String, size: Int64)] = []
        /// `path` is the place in the image; `source` is the file to read, which may be a converted copy.
        var split: (path: String, size: Int64, source: URL)?
        var answerFile: (path: String, text: String)?

        var copySize: Int64 { files.reduce(0) { $0 + $1.size } }
        var totalSize: Int64 { copySize + (split?.size ?? 0) }

        init(source: URL, options: WriteOptions, splitter: URL?,
             limit: Int64 = ImageInfo.fat32Limit) throws {
            let manager = FileManager.default
            guard let walker = manager.enumerator(atPath: source.path) else { throw ImageError.notAnImage }
            while let path = walker.nextObject() as? String {
                let attributes = try manager.attributesOfItem(atPath: source.appendingPathComponent(path).path)
                switch attributes[.type] as? FileAttributeType {
                case .typeDirectory?: directories.append(path)
                case .typeRegular?:
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                    if size <= limit {
                        files.append((path, size))
                    } else if split == nil, ["sources/install.wim", "sources/install.esd"].contains(path.lowercased()) {
                        guard splitter != nil else { throw WriteError.splitterMissing }
                        split = (path, size, source.appendingPathComponent(path))
                    } else {
                        throw WriteError.fileTooLarge(path)
                    }
                default: break
                }
            }
            let names = Set(files.map { $0.path.lowercased() })
            if let config = files.first(where: { $0.path.lowercased() == "efi/boot/boot.cfg" }) {
                let text = String(decoding: try Data(contentsOf: source.appendingPathComponent(config.path)), as: UTF8.self)
                if let missing = WindowsWriter.bootModules(text).first(where: { !names.contains($0) }) {
                    throw WriteError.incompleteImage(missing)
                }
            }
            let arm = names.contains("efi/boot/bootaa64.efi")
            guard arm || names.contains("efi/boot/bootx64.efi") else { throw WriteError.notUEFIBootable }
            if options.legacyBoot {
                guard names.isSuperset(of: ["bootmgr", "boot/bcd"]) else { throw WriteError.notBIOSBootable }
            }
            if let text = WindowsWriter.answerFile(options: options, architecture: arm ? "arm64" : "amd64") {
                let existing = [WindowsWriter.rootAnswerFile, WindowsWriter.pantherAnswerFile]
                guard !existing.contains(where: { names.contains($0.lowercased()) }) else {
                    throw WriteError.hasAnswerFile
                }
                answerFile = (WindowsWriter.answerFilePath(options: options), text)
            }
        }
    }

    /// The files an ESXi boot.cfg loads, as lowercase paths from the root of the drive.
    static func bootModules(_ config: String) -> [String] {
        var values: [String: String] = [:]
        for line in config.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2 { values[pair[0].lowercased()] = pair[1] }
        }
        guard let kernel = values["kernel"], let modules = values["modules"] else { return [] }
        let prefix = values["prefix"].map { $0.hasSuffix("/") ? $0 : $0 + "/" } ?? ""
        return ([kernel] + modules.components(separatedBy: "---")).compactMap { item in
            // A module may be followed by its own arguments.
            guard let name = item.split(separator: " ").first.map(String.init) else { return nil }
            let path = name.hasPrefix("/") ? name : prefix + name
            return path.lowercased().split(separator: "/").joined(separator: "/")
        }
    }

    static let rootAnswerFile = "autounattend.xml"
    static let pantherAnswerFile = "sources/$OEM$/$$/Panther/unattend.xml"

    /// Windows Setup carries an answer file from the root of the drive into the installed system
    /// only when that file has a windowsPE pass. Without one, the later passes are silently lost.
    /// Setup does copy everything under sources/$OEM$/$$ into C:\Windows, and Windows reads
    /// Panther\unattend.xml from there. The two are never used together: one would replace the other.
    static func answerFilePath(options: WriteOptions) -> String {
        options.bypassRequirements ? rootAnswerFile : pantherAnswerFile
    }

    /// The answer file for the chosen options, or nil when none is needed.
    /// Every question that is not answered here is still asked by Windows Setup.
    static func answerFile(options: WriteOptions, architecture: String) -> String? {
        func component(_ name: String, _ body: String) -> String {
            """
            <component name="\(name)" processorArchitecture="\(architecture)" language="neutral" \
            publicKeyToken="31bf3856ad364e35" versionScope="nonSxS" \
            xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
            \(body)
            </component>
            """
        }
        func commands(_ lines: [String]) -> String {
            let items = lines.enumerated().map {
                """
                <RunSynchronousCommand wcm:action="add">
                <Order>\($0.offset + 1)</Order>
                <Path>\($0.element)</Path>
                </RunSynchronousCommand>
                """
            }
            return "<RunSynchronous>\n" + items.joined(separator: "\n") + "\n</RunSynchronous>"
        }

        var passes: [String] = []
        if options.bypassRequirements {
            let checks = ["BypassTPMCheck", "BypassSecureBootCheck", "BypassRAMCheck"].map {
                "reg add HKLM\\SYSTEM\\Setup\\LabConfig /v \($0) /t REG_DWORD /d 1 /f"
            }
            passes.append("<settings pass=\"windowsPE\">\n" + component("Microsoft-Windows-Setup", """
                <UserData>
                <ProductKey>
                <Key />
                </ProductKey>
                </UserData>
                \(commands(checks))
                """) + "\n</settings>")
        }
        if options.skipMicrosoftAccount {
            // Lets setup continue without a network, where the local account page is offered.
            passes.append("<settings pass=\"specialize\">\n" + component("Microsoft-Windows-Deployment", commands([
                "reg add HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\OOBE /v BypassNRO /t REG_DWORD /d 1 /f",
            ])) + "\n</settings>")
            passes.append("<settings pass=\"oobeSystem\">\n" + component("Microsoft-Windows-Shell-Setup", """
                <OOBE>
                <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
                </OOBE>
                """) + "\n</settings>")
        }
        guard !passes.isEmpty else { return nil }
        return """
            <?xml version="1.0" encoding="utf-8"?>
            <unattend xmlns="urn:schemas-microsoft-com:unattend">
            \(passes.joined(separator: "\n"))
            </unattend>

            """
    }

    private static func partitions(of disk: String) throws -> [[String: Any]] {
        let list = try Shell.plist(DriveScanner.diskutil, ["list", "-plist", disk])
        let entries = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        return entries.flatMap { $0["Partitions"] as? [[String: Any]] ?? [] }
    }

    /// With GPT, macOS adds a hidden EFI partition to the drive. Windows Setup may put the boot files of
    /// the new system there, and that Windows then starts only while the USB drive is plugged in (seen on
    /// a real 26H2 installation). So it has to go, and a drive that still has it is never finished.
    private static func removeEFIPartition(from disk: String) throws {
        for partition in try partitions(of: disk) where partition["Content"] as? String == "EFI" {
            guard let id = partition["DeviceIdentifier"] as? String else { throw WriteError.extraPartition }
            do {
                try DriveScanner.retrying { _ = try Shell.run(DriveScanner.diskutil, ["eraseVolume", "free", "none", id]) }
            } catch is CommandError { throw WriteError.extraPartition }
        }
        guard try partitions(of: disk).count == 1 else { throw WriteError.extraPartition }
        try DriveScanner.retrying { _ = try Shell.run(DriveScanner.diskutil, ["mountDisk", disk]) }
    }

    static func mountPoint(of disk: String) throws -> URL {
        for _ in 0..<20 {
            if let path = try partitions(of: disk).filter({ $0["Content"] as? String != "EFI" })
                .compactMap({ $0["MountPoint"] as? String }).first {
                return URL(fileURLWithPath: path)
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw WriteError.volumeNotMounted
    }

    // MARK: Converting

    /// Rewrites a solid image so that it can be split, and returns the new size. The image grows,
    /// because the ordinary compression is weaker.
    static func convert(_ solid: URL, to target: URL, splitter: URL, progress: Progress) throws -> Int64 {
        let size = Int64(try solid.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        let folder = target.deletingLastPathComponent()
        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        guard free >= size * 2 else { throw WriteError.notEnoughSpace(size * 2) }
        progress(.converting, 0, size)
        try Shell.runLong(splitter, ["export", solid.path, "all", target.path, "--compress=LZX"]) {
            guard let part = lastPercent($0) else { return }
            progress(.converting, Int64(part * Double(size)), size)
        }
        return Int64(try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
    }

    // MARK: Copying

    private static let chunk = 4 << 20

    private static func copy(_ plan: Plan, from source: URL, to target: URL,
                             splitter: URL?, progress: Progress) throws {
        progress(.copying, 0, plan.totalSize)
        for path in plan.directories {
            try FileManager.default.createDirectory(at: target.appendingPathComponent(path),
                                                    withIntermediateDirectories: true)
        }
        var done: Int64 = 0
        for file in plan.files {
            try copyFile(source.appendingPathComponent(file.path), target.appendingPathComponent(file.path)) {
                done += Int64($0)
                progress(.copying, done, plan.totalSize)
            }
        }
        if let answer = plan.answerFile {
            let url = target.appendingPathComponent(answer.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data(answer.text.utf8).write(to: url)
        }
        if let split = plan.split, let splitter {
            progress(.splitting, done, plan.totalSize)
            let folder = target.appendingPathComponent(split.path).deletingLastPathComponent()
            try Shell.runLong(splitter, ["split", split.source.path,
                                         folder.appendingPathComponent("install.swm").path, "3800"]) { _ in
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                let written = names.filter { $0.lowercased().hasSuffix(".swm") }.reduce(Int64(0)) { sum, name in
                    let attributes = try? FileManager.default.attributesOfItem(
                        atPath: folder.appendingPathComponent(name).path)
                    return sum + ((attributes?[.size] as? NSNumber)?.int64Value ?? 0)
                }
                progress(.splitting, min(done + written, plan.totalSize), plan.totalSize)
            }
        }
    }

    private static func copyFile(_ from: URL, _ to: URL, wrote: (Int) -> Void) throws {
        let input = try FileHandle(forReadingFrom: from)
        defer { try? input.close() }
        try Data().write(to: to)
        let output = try FileHandle(forWritingTo: to)
        defer { try? output.close() }
        // Uncached, so progress is real and verification reads the drive, not memory.
        _ = fcntl(output.fileDescriptor, F_NOCACHE, 1)
        while try autoreleasepool(invoking: { () -> Bool in
            try Task.checkCancellation()
            guard let data = try input.read(upToCount: chunk), !data.isEmpty else { return false }
            try output.write(contentsOf: data)
            wrote(data.count)
            return true
        }) {}
        try output.synchronize()
    }

    // MARK: Verification

    private static func verify(_ plan: Plan, from source: URL, on target: URL,
                               splitter: URL?, progress: Progress) throws {
        progress(.verifying, 0, plan.totalSize)
        var done: Int64 = 0
        for file in plan.files {
            let same = try sameContents(source.appendingPathComponent(file.path),
                                        target.appendingPathComponent(file.path)) {
                done += Int64($0)
                progress(.verifying, done, plan.totalSize)
            }
            guard same else { throw WriteError.verificationFailed(file.path) }
        }
        if let answer = plan.answerFile {
            guard try Data(contentsOf: target.appendingPathComponent(answer.path)) == Data(answer.text.utf8)
            else { throw WriteError.verificationFailed(answer.path) }
        }
        if let split = plan.split, let splitter {
            let folder = target.appendingPathComponent(split.path).deletingLastPathComponent()
            try Shell.runLong(splitter, ["verify", folder.appendingPathComponent("install.swm").path,
                                         "--ref=" + folder.appendingPathComponent("install*.swm").path]) {
                guard let part = lastPercent($0) else { return }
                progress(.verifying, done + Int64(part * Double(split.size)), plan.totalSize)
            }
        }
    }

    /// The last "(NN%)" in a tool's output, as 0...1.
    static func lastPercent(_ text: String) -> Double? {
        let part = text.components(separatedBy: "%)").dropLast().last?.split(separator: "(").last
        return part.flatMap { Double($0) }.map { min(max($0, 0), 100) / 100 }
    }

    static func sameContents(_ a: URL, _ b: URL, read: (Int) -> Void = { _ in }) throws -> Bool {
        let first = try FileHandle(forReadingFrom: a), second = try FileHandle(forReadingFrom: b)
        defer { try? first.close(); try? second.close() }
        _ = fcntl(second.fileDescriptor, F_NOCACHE, 1)
        while true {
            try Task.checkCancellation()
            let size = try autoreleasepool { () -> Int? in
                let x = try first.read(upToCount: chunk) ?? Data()
                let y = try second.read(upToCount: chunk) ?? Data()
                return x == y ? x.count : nil
            }
            guard let size else { return false }
            if size == 0 { return true }
            read(size)
        }
    }
}
