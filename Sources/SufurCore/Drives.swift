import Foundation

public struct Drive: Identifiable, Hashable, Sendable {
    public let id: String          // e.g. "disk4"
    public let name: String
    public let size: Int64
    public let bus: String
    public let isRemovableMedia: Bool
    public let volumes: [String]

    public init(id: String, name: String, size: Int64, bus: String,
                isRemovableMedia: Bool, volumes: [String]) {
        self.id = id
        self.name = name
        self.size = size
        self.bus = bus
        self.isRemovableMedia = isRemovableMedia
        self.volumes = volumes
    }

    /// The same device, whatever volumes are mounted at the moment.
    func isSameDevice(as other: Drive) -> Bool {
        id == other.id && name == other.name && size == other.size && bus == other.bus
    }
}

public enum DriveScanner {
    static let diskutil = "/usr/sbin/diskutil"

    /// Lists drives that may be offered as a target. Read-only.
    /// Throws when the startup disk cannot be determined, so nothing is listed in doubt.
    public static func scan(includeHardDrives: Bool) throws -> [Drive] {
        let startup = try startupDisks()
        let list = try Shell.plist(diskutil, ["list", "-plist", "external", "physical"])
        let entries = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let id = entry["DeviceIdentifier"] as? String,
                  // A drive unplugged mid-scan is simply left out.
                  let info = try? Shell.plist(diskutil, ["info", "-plist", id]) else { return nil }
            return makeDrive(entry: entry, info: info, startupDisks: startup,
                             includeHardDrives: includeHardDrives)
        }
    }

    /// Runs `body` again after a pause when it fails, because Spotlight and other apps often hold
    /// a drive for a moment.
    static func retrying(_ times: Int = 5, pause: TimeInterval = 2, _ body: () throws -> Void) throws {
        for _ in 1..<times {
            try Task.checkCancellation()
            do { return try body() } catch is CommandError { Thread.sleep(forTimeInterval: pause) }
        }
        try body()
    }

    /// Unmounts every volume of a drive that is about to be erased.
    static func release(_ disk: String, pause: TimeInterval = 2) throws {
        do { try retrying(pause: pause) { _ = try Shell.run(diskutil, ["unmountDisk", disk]) } }
        catch is CommandError { throw WriteError.driveBusy }
    }

    /// False when macOS keeps the drive in use. What was written is complete either way.
    static func eject(_ disk: String, pause: TimeInterval = 2) -> Bool {
        (try? retrying(3, pause: pause) { _ = try Shell.run(diskutil, ["eject", disk]) }) != nil
    }

    /// Applies every safety rule. A missing property always counts against the drive.
    static func makeDrive(entry: [String: Any], info: [String: Any],
                          startupDisks: Set<String>, includeHardDrives: Bool) -> Drive? {
        guard let id = info["DeviceIdentifier"] as? String,
              id == entry["DeviceIdentifier"] as? String,
              !startupDisks.contains(id),
              info["WholeDisk"] as? Bool == true,
              info["Internal"] as? Bool == false,
              info["VirtualOrPhysical"] as? String == "Physical",
              info["OSInternalMedia"] as? Bool == false,
              info["WritableMedia"] as? Bool == true,
              let size = (info["Size"] as? NSNumber)?.int64Value, size > 0
        else { return nil }

        let removable = info["RemovableMedia"] as? Bool ?? false
        guard removable || includeHardDrives else { return nil }

        let partitions = entry["Partitions"] as? [[String: Any]] ?? []
        let volumes = ([entry] + partitions)
            .filter { $0["Content"] as? String != "EFI" }
            .compactMap { $0["VolumeName"] as? String }
            .filter { !$0.isEmpty }
        let name = (info["MediaName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        return Drive(id: id, name: name.isEmpty ? id : name, size: size,
                     bus: info["BusProtocol"] as? String ?? "",
                     isRemovableMedia: removable, volumes: volumes)
    }

    /// Whole disks that hold the running system, including the physical disks under APFS.
    static func startupDisks() throws -> Set<String> {
        let disks = startupDisks(rootInfo: try Shell.plist(diskutil, ["info", "-plist", "/"]))
        guard !disks.isEmpty else {
            throw CommandError(command: "diskutil", status: 0, message: "Startup disk not found")
        }
        return disks
    }

    static func startupDisks(rootInfo: [String: Any]) -> Set<String> {
        var ids: [String] = []
        if let parent = rootInfo["ParentWholeDisk"] as? String { ids.append(parent) }
        for store in rootInfo["APFSPhysicalStores"] as? [[String: Any]] ?? [] {
            if let id = store["APFSPhysicalStore"] as? String { ids.append(id) }
        }
        return Set(ids.compactMap(wholeDisk))
    }

    /// "disk4s2" -> "disk4"
    static func wholeDisk(_ id: String) -> String? {
        guard let range = id.range(of: "^disk[0-9]+", options: .regularExpression) else { return nil }
        return String(id[range])
    }
}
