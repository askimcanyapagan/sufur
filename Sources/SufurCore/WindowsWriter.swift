import Foundation

public enum WriteError: Error, Equatable {
    case notUEFIBootable
    case fileTooLarge(String)
    case splitterMissing
    case driveTooSmall
    case driveChanged
    case hasAnswerFile
    case volumeNotMounted
    case verificationFailed(String)
    case accessDenied
    case incompleteImage(String)
}

public enum WritePhase: Sendable { case preparing, erasing, copying, splitting, verifying }

/// Creates a UEFI-bootable FAT32 installer by copying files, for Windows and ESXi. Blocking: call off the main thread.
public enum WindowsWriter {
    /// Phase, bytes done, bytes in total. Copying and splitting share one count.
    public typealias Progress = (WritePhase, Int64, Int64) -> Void

    /// Erases `drive` and writes the image to it.
    /// The drive must still look exactly as it did when the user confirmed it.
    public static func write(image: URL, to drive: Drive, options: WriteOptions,
                             splitter: URL?, progress: Progress) throws {
        try write(image: image, disk: drive.id, diskSize: drive.size, options: options,
                  splitter: splitter, progress: progress) {
            let present = try DriveScanner.scan(includeHardDrives: !drive.isRemovableMedia)
            guard present.contains(drive) else { throw WriteError.driveChanged }
        }
        _ = try Shell.run(DriveScanner.diskutil, ["eject", drive.id])
    }

    /// `recheck` runs immediately before the disk is erased and throws to prevent it.
    static func write(image: URL, disk: String, diskSize: Int64, options: WriteOptions,
                      splitter: URL?, progress: Progress, recheck: () throws -> Void) throws {
        progress(.preparing, 0, 0)
        try ImageInspector.withMounted(image) { source in
            // Everything that can be refused is refused here, while the disk is untouched.
            let plan = try Plan(source: source, options: options, splitter: splitter)
            guard plan.totalSize + 300_000_000 < diskSize else { throw WriteError.driveTooSmall }
            try Task.checkCancellation()
            try recheck()

            progress(.erasing, 0, 0)
            let label = WriteOptions.fatLabel(options.volumeLabel).trimmingCharacters(in: .whitespaces)
            _ = try Shell.run(DriveScanner.diskutil,
                              ["eraseDisk", "FAT32", label.isEmpty ? "WINDOWS" : label,
                               options.scheme.rawValue, disk])
            var target = try mountPoint(of: disk)
            try copy(plan, from: source, to: target, splitter: splitter, progress: progress)
            // Unmounting writes out everything still in memory and empties the cache, so that
            // verification really reads the drive.
            _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk])
            guard options.verify else { return }
            _ = try Shell.run(DriveScanner.diskutil, ["mountDisk", disk])
            target = try mountPoint(of: disk)
            try verify(plan, from: source, on: target, splitter: splitter, progress: progress)
        }
    }

    struct Plan {
        var directories: [String] = []
        var files: [(path: String, size: Int64)] = []
        var split: (path: String, size: Int64)?
        var answerFile: (path: String, text: String)?

        var copySize: Int64 { files.reduce(0) { $0 + $1.size } }
        var totalSize: Int64 { copySize + (split?.size ?? 0) }

        init(source: URL, options: WriteOptions, splitter: URL?) throws {
            let manager = FileManager.default
            guard let walker = manager.enumerator(atPath: source.path) else { throw ImageError.notAnImage }
            while let path = walker.nextObject() as? String {
                let attributes = try manager.attributesOfItem(atPath: source.appendingPathComponent(path).path)
                switch attributes[.type] as? FileAttributeType {
                case .typeDirectory?: directories.append(path)
                case .typeRegular?:
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                    if size <= ImageInfo.fat32Limit {
                        files.append((path, size))
                    } else if path.lowercased() == "sources/install.wim" {
                        guard splitter != nil else { throw WriteError.splitterMissing }
                        split = (path, size)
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

    static func mountPoint(of disk: String) throws -> URL {
        for _ in 0..<20 {
            let list = try Shell.plist(DriveScanner.diskutil, ["list", "-plist", disk])
            let entries = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
            let partitions = entries.flatMap { $0["Partitions"] as? [[String: Any]] ?? [] }
            if let path = partitions.filter({ $0["Content"] as? String != "EFI" })
                .compactMap({ $0["MountPoint"] as? String }).first {
                return URL(fileURLWithPath: path)
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw WriteError.volumeNotMounted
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
            try Shell.runLong(splitter, ["split", source.appendingPathComponent(split.path).path,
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
