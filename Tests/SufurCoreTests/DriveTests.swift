import Testing
@testable import SufurCore

private let entry: [String: Any] = [
    "DeviceIdentifier": "disk4",
    "Partitions": [["Content": "EFI", "VolumeName": "EFI"],
                   ["Content": "Microsoft Basic Data", "VolumeName": "Photos"]],
]

private func make(_ changes: [String: Any] = [:], remove: String? = nil,
                  startup: Set<String> = ["disk0", "disk3"], hardDrives: Bool = false) -> Drive? {
    var info: [String: Any] = [
        "DeviceIdentifier": "disk4", "WholeDisk": true, "Internal": false,
        "VirtualOrPhysical": "Physical", "OSInternalMedia": false, "WritableMedia": true,
        "RemovableMedia": true, "Size": 250_148_290_560, "BusProtocol": "USB",
        "MediaName": "Test Stick",
    ]
    info.merge(changes) { $1 }
    if let remove { info[remove] = nil }
    return DriveScanner.makeDrive(entry: entry, info: info, startupDisks: startup,
                                  includeHardDrives: hardDrives)
}

@Test func acceptsUSBStickAndNamesItsVolumes() {
    #expect(make()?.volumes == ["Photos"])
    #expect(make()?.name == "Test Stick")
}

@Test func rejectsUnsafeDrives() {
    #expect(make(["Internal": true]) == nil)
    #expect(make(["VirtualOrPhysical": "Virtual"]) == nil)
    #expect(make(["OSInternalMedia": true]) == nil)
    #expect(make(["WritableMedia": false]) == nil)
    #expect(make(["WholeDisk": false]) == nil)
    #expect(make(["Size": 0]) == nil)
    #expect(make(["DeviceIdentifier": "disk5"]) == nil)
    #expect(make(startup: ["disk4"], hardDrives: true) == nil)
}

@Test(arguments: ["Internal", "WholeDisk", "VirtualOrPhysical", "OSInternalMedia", "WritableMedia", "Size"])
func rejectsWhenPropertyIsMissing(key: String) { #expect(make(remove: key) == nil) }

@Test func hidesHardDrivesByDefault() {
    #expect(make(["RemovableMedia": false]) == nil)
    #expect(make(["RemovableMedia": false], hardDrives: true) != nil)
}

@Test func findsPhysicalDiskUnderAPFS() {
    let root: [String: Any] = ["ParentWholeDisk": "disk3",
                               "APFSPhysicalStores": [["APFSPhysicalStore": "disk0s2"]]]
    #expect(DriveScanner.startupDisks(rootInfo: root) == ["disk3", "disk0"])
}

@Test func realStartupDiskIsFoundAndNeverListed() throws {
    let startup = try DriveScanner.startupDisks()
    #expect(!startup.isEmpty)
    #expect(try DriveScanner.scan(includeHardDrives: true).allSatisfy { !startup.contains($0.id) })
}
