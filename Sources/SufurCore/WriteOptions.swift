import CryptoKit
import Foundation

/// The user's choices for a FAT32 (Windows) drive.
public struct WriteOptions: Equatable, Sendable {
    /// The layout of the USB drive only; it does not decide how Windows Setup partitions the computer's disk.
    public enum PartitionScheme: String, CaseIterable, Sendable { case mbr = "MBR", gpt = "GPT" }

    /// Skip Windows 11's TPM, Secure Boot and RAM checks.
    public var bypassRequirements = false
    /// Let the user create a local account in Windows Setup instead of requiring a Microsoft account.
    public var skipMicrosoftAccount = false
    public var scheme = PartitionScheme.mbr {
        didSet { if scheme == .gpt { legacyBoot = false } }
    }
    /// Also start on computers with a legacy BIOS. Needs MBR and asks for the Mac password.
    public var legacyBoot = false {
        didSet { if legacyBoot { scheme = .mbr } }
    }
    public var volumeLabel = ""
    /// Read everything back and compare after writing.
    public var verify = true

    public init() {}

    /// FAT labels hold at most 11 characters from a limited uppercase ASCII set.
    public static func fatLabel(_ text: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_- ")
        let plain = text.replacingOccurrences(of: "ı", with: "i")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
            .uppercased(with: Locale(identifier: "en_US"))
        return String(plain.filter(allowed.contains).prefix(11))
    }
}

public enum Checksum {
    /// SHA-256 as lowercase hex. Stops with CancellationError when the task is cancelled.
    public static func sha256(_ url: URL, progress: (Double) -> Void = { _ in }) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        var hash = SHA256()
        var done: UInt64 = 0
        while true {
            try Task.checkCancellation()
            let more = try autoreleasepool { () -> Bool in
                guard let chunk = try handle.read(upToCount: 8 << 20), !chunk.isEmpty else { return false }
                hash.update(data: chunk)
                done += UInt64(chunk.count)
                return true
            }
            guard more else { break }
            progress(total == 0 ? 1 : min(1, Double(done) / Double(total)))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
