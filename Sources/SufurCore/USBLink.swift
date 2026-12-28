import Foundation
import IOKit

/// How a USB drive is connected, read from the I/O registry.
public struct USBLink: Equatable, Sendable {
    /// 2 is USB 2.0 High Speed; 3 and above are USB 3.
    public let speed: Int
    /// The device's bcdUSB. USB 3 devices report 0x0210 when they fall back to USB 2.
    public let version: Int

    public init(speed: Int, version: Int) {
        self.speed = speed
        self.version = version
    }

    /// Likely a USB 3 drive held back by its port, hub, adapter or cable.
    public var isHeldBack: Bool { speed <= 2 && version >= 0x0210 }

    public static func of(disk: String) -> USBLink? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, disk))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func number(_ key: String) -> Int? {
            let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
            return (IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString,
                                                    kCFAllocatorDefault, options) as? NSNumber)?.intValue
        }
        guard let speed = number("Device Speed"), let version = number("bcdUSB") else { return nil }
        return USBLink(speed: speed, version: version)
    }
}
