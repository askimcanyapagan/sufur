import Foundation

/// Makes a freshly erased MBR drive with one FAT32 partition start BOOTMGR on a legacy BIOS too.
/// It still starts with UEFI, which ignores this code.
enum LegacyBoot {
    private static let sector = 512
    private static let stage2Sector = 12

    /// The drive must be unmounted. `recheck` runs once the drive is open, because the password
    /// prompt can stay up long enough for the drive to be swapped.
    static func install(on disk: String, recheck: () throws -> Void) throws {
        let device = try DeviceAccess.open("/dev/r\(disk)")
        defer { close(device) }
        try recheck()
        let table = try RawWriter.get(4096, device, at: 0)
        let start = Int64(try firstSector(ofPartitionIn: table))
        let area = try RawWriter.get(16 * sector, device, at: start * Int64(sector))
        // The partition first: until the table is marked active, the drive is an ordinary UEFI drive.
        let newArea = try partition(area, startingAt: UInt32(start))
        let newTable = try masterRecord(table)
        try RawWriter.put(newArea, device, at: start * Int64(sector))
        try RawWriter.put(newTable, device, at: 0)
        guard try RawWriter.get(newArea.count, device, at: start * Int64(sector)) == newArea,
              try RawWriter.get(newTable.count, device, at: 0) == newTable
        else { throw WriteError.legacyBootFailed }
    }

    /// Refuses anything but the layout that `diskutil eraseDisk FAT32 … MBR` makes.
    static func firstSector(ofPartitionIn table: Data) throws -> UInt32 {
        let entries = (0..<4).map { 446 + $0 * 16 }
        guard table.count >= sector, table[510] == 0x55, table[511] == 0xAA,
              [0x0B, 0x0C].contains(table[entries[0] + 4]),
              entries.dropFirst().allSatisfy({ table[$0 + 4] == 0 })
        else { throw WriteError.legacyBootFailed }
        let start = number(table, entries[0] + 8)
        guard start > 0 else { throw WriteError.legacyBootFailed }
        return start
    }

    static func masterRecord(_ table: Data) throws -> Data {
        _ = try firstSector(ofPartitionIn: table)
        var result = table
        result.replaceSubrange(0..<BootCode.mbr.count, with: BootCode.mbr)
        // Windows tells disks apart by this signature.
        if number(result, 440) == 0 { put(UInt32.random(in: 1...UInt32.max), in: &result, 440) }
        result[446] = 0x80        // active
        result[446 + 4] = 0x0C    // FAT32, addressed by sector number
        return result
    }

    /// `area` is the start of the partition: the boot sector and the reserved sectors after it.
    static func partition(_ area: Data, startingAt start: UInt32) throws -> Data {
        guard area.count >= 16 * sector, area[510] == 0x55, area[511] == 0xAA,
              area[11] == 0, area[12] == 2,                                   // 512-byte sectors
              Int(area[14]) | Int(area[15]) << 8 >= 16,                       // reserved sectors
              area.subdata(in: 0x52..<0x5A) == Data("FAT32   ".utf8)
        else { throw WriteError.legacyBootFailed }
        var result = area
        result.replaceSubrange(0..<3, with: [0xEB, 0x58, 0x90])
        put(start, in: &result, 0x1C)
        result[0x40] = 0x80
        result.replaceSubrange(0x5A..<0x5A + BootCode.vbr.count, with: BootCode.vbr)
        let backup = Int(area[0x32]) | Int(area[0x33]) << 8
        if (1..<stage2Sector).contains(backup) {
            let first = result.subdata(in: 0..<sector)
            result.replaceSubrange(backup * sector..<(backup + 1) * sector, with: first)
        }
        let place = stage2Sector * sector
        result.replaceSubrange(place..<place + BootCode.stage2.count, with: BootCode.stage2)
        return result
    }

    private static func number(_ data: Data, _ at: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(data[at + $1]) << UInt32(8 * $1) }
    }

    private static func put(_ value: UInt32, in data: inout Data, _ at: Int) {
        for i in 0..<4 { data[at + i] = UInt8(truncatingIfNeeded: value >> UInt32(8 * i)) }
    }
}
