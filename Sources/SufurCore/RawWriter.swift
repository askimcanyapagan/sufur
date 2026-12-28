import Foundation

/// Copies an image byte for byte onto a drive, for Linux and other hybrid images.
/// Blocking: call off the main thread.
public enum RawWriter {
    public static func write(image: URL, to drive: Drive, verify: Bool,
                             progress: WindowsWriter.Progress) throws {
        try write(image: image, disk: drive.id, diskSize: drive.size, verify: verify, progress: progress) {
            let present = try DriveScanner.scan(includeHardDrives: !drive.isRemovableMedia)
            // Volumes may differ: they were just unmounted.
            guard present.contains(where: {
                $0.id == drive.id && $0.name == drive.name && $0.size == drive.size && $0.bus == drive.bus
            }) else { throw WriteError.driveChanged }
        }
        _ = try Shell.run(DriveScanner.diskutil, ["eject", drive.id])
    }

    private static let chunk = 4 << 20
    /// Raw devices accept whole sectors only; 4096 suits every sector size in use.
    private static let sector = 4096

    /// `recheck` throws to prevent writing. It runs before the disk is unmounted, and again once
    /// it is open: the password prompt can stay up long enough for the drive to be swapped.
    static func write(image: URL, disk: String, diskSize: Int64, verify: Bool,
                      progress: WindowsWriter.Progress, recheck: () throws -> Void) throws {
        progress(.preparing, 0, 0)
        let input = try FileHandle(forReadingFrom: image)
        defer { try? input.close() }
        let size = Int64(try input.seekToEnd())
        guard size > 0 else { throw ImageError.empty }
        guard size <= diskSize else { throw WriteError.driveTooSmall }

        try recheck()
        _ = try Shell.run(DriveScanner.diskutil, ["unmountDisk", disk])
        let device = try DeviceAccess.open("/dev/r\(disk)")
        defer { close(device) }
        try recheck()
        try Task.checkCancellation()

        // The start of the image goes last, so an interrupted drive never looks finished.
        // The end of the disk is cleared because an old GPT leaves a second copy there.
        progress(.copying, 0, size)
        let head = Int(min(Int64(chunk), size))
        try put(Data(count: padded(head)), device, at: 0)
        let tail = diskSize / Int64(sector) * Int64(sector) - Int64(1 << 20)
        if tail >= Int64(padded(Int(size))) { try put(Data(count: 1 << 20), device, at: tail) }

        var done: Int64 = 0
        func copyBlock(at offset: Int64) throws -> Int {
            try autoreleasepool {
                try Task.checkCancellation()
                let data = try block(input, at: offset, size: size)
                try put(pad(data), device, at: offset)
                done += Int64(data.count)
                progress(.copying, done, size)
                return data.count
            }
        }
        var offset = Int64(head)
        while offset < size { offset += Int64(try copyBlock(at: offset)) }
        _ = try copyBlock(at: 0)
        // Ask the drive to empty its own cache. Not every USB drive supports this.
        let synchronizeCache: UInt = 0x2000_6416   // DKIOCSYNCHRONIZECACHE
        _ = ioctl(device, synchronizeCache)

        guard verify else { return }
        progress(.verifying, 0, size)
        offset = 0
        while offset < size {
            offset += try autoreleasepool {
                try Task.checkCancellation()
                let expected = try block(input, at: offset, size: size)
                // Raw devices are not cached, so this reads the drive itself.
                guard try get(padded(expected.count), device, at: offset).prefix(expected.count) == expected
                else { throw WriteError.verificationFailed("\(offset / 1_000_000) MB") }
                return Int64(expected.count)
            }
            progress(.verifying, offset, size)
        }
    }

    private static func padded(_ count: Int) -> Int { (count + sector - 1) / sector * sector }

    private static func pad(_ data: Data) -> Data {
        data.count % sector == 0 ? data : data + Data(count: padded(data.count) - data.count)
    }

    /// Fails on a short read: a truncated image must never pass as written.
    private static func block(_ input: FileHandle, at offset: Int64, size: Int64) throws -> Data {
        try input.seek(toOffset: UInt64(offset))
        let wanted = Int(min(Int64(chunk), size - offset))
        let data = try input.read(upToCount: wanted) ?? Data()
        guard data.count == wanted else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    private static func put(_ data: Data, _ device: Int32, at offset: Int64) throws {
        try data.withUnsafeBytes { bytes in
            var done = 0
            while done < bytes.count {
                let count = pwrite(device, bytes.baseAddress! + done, bytes.count - done, offset + Int64(done))
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                done += count
            }
        }
    }

    private static func get(_ count: Int, _ device: Int32, at offset: Int64) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { bytes in
            var done = 0
            while done < count {
                let read = pread(device, bytes.baseAddress! + done, count - done, offset + Int64(done))
                if read < 0, errno == EINTR { continue }
                guard read > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                done += read
            }
        }
        return data
    }
}

enum DeviceAccess {
    /// Opens a device for reading and writing. When that needs an administrator, macOS itself
    /// asks through its authopen tool; Sufur never sees the password.
    static func open(_ path: String, helper: String = "/usr/libexec/authopen") throws -> Int32 {
        let direct = Darwin.open(path, O_RDWR)
        if direct >= 0 { return direct }
        guard errno == EACCES || errno == EPERM else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return try openWithHelper(path, helper: helper)
    }

    static func openWithHelper(_ path: String, helper: String) throws -> Int32 {
        var pair: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(pair[0]) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: helper)
        process.arguments = ["-stdoutpipe", "-o", "\(O_RDWR)", path]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = FileHandle(fileDescriptor: pair[1], closeOnDealloc: false)
        do { try process.run() } catch { close(pair[1]); throw error }
        close(pair[1])   // so that receiving ends when the helper quits without an answer
        let received = receiveDescriptor(pair[0])
        process.waitUntilExit()
        guard let received else { throw WriteError.accessDenied }
        return received
    }

    /// Receives one file descriptor sent with SCM_RIGHTS.
    private static func receiveDescriptor(_ socket: Int32) -> Int32? {
        let headerSize = MemoryLayout<cmsghdr>.size   // 12; the descriptor follows directly
        var control = [UInt8](repeating: 0, count: 64), payload = [UInt8](repeating: 0, count: 64)
        let length: Int = control.withUnsafeMutableBytes { control in
            payload.withUnsafeMutableBytes { payload in
                var part = iovec(iov_base: payload.baseAddress, iov_len: payload.count)
                return withUnsafeMutablePointer(to: &part) { part in
                    var message = msghdr()
                    message.msg_iov = part
                    message.msg_iovlen = 1
                    message.msg_control = control.baseAddress
                    message.msg_controllen = socklen_t(control.count)
                    var result = recvmsg(socket, &message, 0)
                    while result < 0, errno == EINTR { result = recvmsg(socket, &message, 0) }
                    return result < 0 ? -1 : Int(message.msg_controllen)
                }
            }
        }
        guard length >= headerSize + 4 else { return nil }
        return control.withUnsafeBytes { bytes in
            let header = bytes.loadUnaligned(as: cmsghdr.self)
            guard header.cmsg_level == SOL_SOCKET, header.cmsg_type == SCM_RIGHTS else { return nil }
            return bytes.loadUnaligned(fromByteOffset: headerSize, as: Int32.self)
        }
    }
}
