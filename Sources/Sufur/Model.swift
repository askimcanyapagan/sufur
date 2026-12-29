import AppKit
import DiskArbitration
import SufurCore
import UniformTypeIdentifiers

enum Language: String {
    case tr, en

    /// The saved choice, else Turkish when it is the user's first language.
    static var current: Language = {
        if let saved = UserDefaults.standard.string(forKey: "language").flatMap(Language.init) { return saved }
        return Locale.preferredLanguages.first?.hasPrefix("tr") == true ? .tr : .en
    }()
}

/// Light or dark. Sufur follows the system until the user picks the other one.
@MainActor
enum Theme {
    static func applySaved() {
        guard let saved = UserDefaults.standard.string(forKey: "theme") else { return }
        NSApp.appearance = NSAppearance(named: saved == "dark" ? .darkAqua : .aqua)
    }

    static func set(dark: Bool) {
        let systemIsDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        // Choosing what the system already shows means following it again.
        if dark == systemIsDark {
            UserDefaults.standard.removeObject(forKey: "theme")
            NSApp.appearance = nil
        } else {
            UserDefaults.standard.set(dark ? "dark" : "light", forKey: "theme")
            applySaved()
        }
    }
}

func L(_ tr: String, _ en: String) -> String { Language.current == .tr ? tr : en }

func formatTime(_ seconds: Double) -> String {
    if seconds < 60 { return L("1 dakikadan az", "less than a minute") }
    let minutes = Int((seconds / 60).rounded(.up))
    if minutes < 60 { return L("yaklaşık \(minutes) dk", "about \(minutes) min") }
    return L("yaklaşık \(minutes / 60) sa \(minutes % 60) dk", "about \(minutes / 60) h \(minutes % 60) min")
}

func formatSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

@MainActor
final class Model: ObservableObject {
    enum Sheet: String, Identifiable { case about, log, checksum, update; var id: String { rawValue } }

    @Published var drives: [Drive] = []
    @Published var selectedDrive: String?
    @Published var showHardDrives = false { didSet { refresh() } }
    @Published var imageURL: URL?
    @Published var image: ImageInfo?
    @Published var inspecting = false
    @Published var dropTargeted = false
    @Published var driveError: String?
    @Published var imageError: String?
    @Published var options = WriteOptions()
    @Published var showAdvancedDrive = false
    @Published var showAdvancedFormat = false
    @Published var sheet: Sheet?
    @Published var checksum: String?
    @Published var checksumProgress: Double?
    @Published var log: [String] = []
    @Published var language = Language.current {
        didSet {
            Language.current = language
            UserDefaults.standard.set(language.rawValue, forKey: "language")
        }
    }

    enum Update: Equatable { case checking, current, available(String), failed }
    @Published var update = Update.checking

    func checkForUpdate() {
        update = .checking
        sheet = .update
        Task {
            do {
                let newer = try await UpdateCheck.newerVersion(than: appVersion)
                remember(newer)
                update = newer.map(Update.available) ?? .current
            } catch {
                update = .failed
                note(L("Güncelleme denetlenemedi: ", "Update check failed: ") + error.localizedDescription)
            }
        }
    }

    /// Shown above the settings until the user closes it.
    @Published var newVersion: String?
    @Published var checksDaily = UserDefaults.standard.object(forKey: "checksDaily") as? Bool ?? true {
        didSet { UserDefaults.standard.set(checksDaily, forKey: "checksDaily") }
    }

    /// Runs when the window opens. Stays silent on failure: being offline is not a problem here.
    func checkDaily() {
        guard checksDaily else { return }
        // A version found earlier is shown again without going online.
        if let known = UserDefaults.standard.string(forKey: "newVersion"),
           UpdateCheck.isVersion(known, newerThan: appVersion) { newVersion = known }
        guard UpdateCheck.isDue(last: UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date) else { return }
        Task {
            do { remember(try await UpdateCheck.newerVersion(than: appVersion)) } catch {}
        }
    }

    private func remember(_ newer: String?) {
        newVersion = newer
        UserDefaults.standard.set(newer, forKey: "newVersion")
        UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
    }

    enum Outcome: Equatable { case success, successStillInUse, cancelled, failure(String) }
    @Published var confirming = false
    @Published var phase: WritePhase?
    @Published var writeProgress = 0.0
    @Published var writeSpeed: Double?
    @Published var secondsLeft: Double?
    @Published var links: [String: USBLink] = [:]
    private var meter = SpeedMeter()
    @Published var outcome: Outcome?
    private var writing: Task<Void, Never>?

    private var session: DASession?
    private var pending: Task<Void, Never>?
    private var hashing: Task<Void, Never>?

    /// The wimlib-imagex that build-app.sh puts inside the app.
    static var splitter: URL? { Bundle.main.url(forAuxiliaryExecutable: "wimlib-imagex") }

    var canStart: Bool {
        guard phase == nil, !inspecting, let image, let drive, image.size <= drive.size,
              image.method != .unsupported else { return false }
        return true
    }

    /// Called only from the confirmation dialog, with the drive that dialog named.
    func startWriting(to drive: Drive) {
        guard canStart, let url = imageURL, let image else { return }
        cancelChecksum()
        let options = options, splitter = Self.splitter
        outcome = nil
        phase = .preparing
        writeProgress = 0
        writeSpeed = nil
        secondsLeft = nil
        meter = SpeedMeter()
        note(L("Yazılıyor: ", "Writing: ") + "\(url.lastPathComponent) → \(drive.id) (\(drive.name))")
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled], reason: "Writing a USB drive")
        writing = Task {
            let work = Task.detached { [weak self] () throws -> Bool in
                var last: (phase: WritePhase, time: TimeInterval)?
                let progress: WindowsWriter.Progress = { phase, done, total in
                    let now = ProcessInfo.processInfo.systemUptime
                    if let last, last.phase == phase, now - last.time < 0.5 { return }
                    last = (phase, now)
                    Task { @MainActor in
                        guard let self, self.phase != nil else { return }
                        if self.phase != phase { self.note("  \(phase)") }
                        // Converting and reading back run at their own speed, so they are measured separately.
                        if phase != self.phase, phase == .copying || phase == .verifying { self.meter = SpeedMeter() }
                        self.phase = phase
                        self.writeProgress = total > 0 ? min(1, Double(done) / Double(total)) : 0
                        if total > 0 { self.meter.add(bytes: done, at: now) }
                        self.writeSpeed = self.meter.speed
                        self.secondsLeft = self.meter.secondsLeft(total: total)
                    }
                }
                if image.method == .raw {
                    return try RawWriter.write(image: url, to: drive, verify: options.verify, progress: progress)
                } else {
                    return try WindowsWriter.write(image: url, to: drive, options: options, splitter: splitter,
                                            progress: progress)
                }
            }
            let result = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
            ProcessInfo.processInfo.endActivity(activity)
            phase = nil
            writing = nil
            switch result {
            case .success(let ejected): outcome = ejected ? .success : .successStillInUse
            case .failure(is CancellationError): outcome = .cancelled
            case .failure(let error): outcome = .failure(Self.message(error))
            }
            note("\(outcome.map { "\($0)" } ?? "")")
            refresh()
        }
    }

    func cancelWriting() { writing?.cancel() }

    private static func imageMessage(_ error: Error) -> String {
        switch error as? ImageError {
        case .empty?:
            return L("Bu dosya boş. İndirme sürüyorsa bitince yeniden seç.",
                     "This file is empty. If it is still downloading, select it again when done.")
        case .notAnImage?:
            return L("Bu dosya geçerli bir ISO imajı değil.", "This file is not a valid ISO image.")
        case .truncated(let expected, let actual)?:
            return L("Bu ISO eksik: \(formatSize(expected)) olmalı ama \(formatSize(actual)). İndirme yarım kalmış olabilir, yeniden indir.",
                     "This ISO is incomplete: it should be \(formatSize(expected)) but is \(formatSize(actual)). The download may have been cut short; download it again.")
        case nil: return error.localizedDescription
        }
    }

    private static func message(_ error: Error) -> String {
        if case .truncated? = error as? ImageError {
            return imageMessage(error) + " " + L("Bellek silinmedi.", "The drive was not erased.")
        }
        guard let error = error as? WriteError else { return error.localizedDescription }
        switch error {
        case .notUEFIBootable:
            return L("Bu imaj UEFI ile açılmıyor. Bellek silinmedi.",
                     "This image cannot boot with UEFI. The drive was not erased.")
        case .fileTooLarge(let name):
            return L("\(name) 4 GB'tan büyük ve bölünemiyor. Bellek silinmedi.",
                     "\(name) is over 4 GB and cannot be split. The drive was not erased.")
        case .splitterMissing:
            return L("install.wim 4 GB'tan büyük ama uygulamadaki wimlib eksik. Sufur'u yeniden indir. Bellek silinmedi.",
                     "install.wim is over 4 GB but wimlib is missing from the app. Download Sufur again. The drive was not erased.")
        case .driveTooSmall:
            return L("USB bellek küçük. Bellek silinmedi.", "The USB drive is too small. It was not erased.")
        case .notEnoughSpace(let bytes):
            return L("Bu Windows imajını dönüştürmek için Mac'te \(formatSize(bytes)) boş yer gerekiyor. Bellek silinmedi.",
                     "Converting this Windows image needs \(formatSize(bytes)) of free space on the Mac. The drive was not erased.")
        case .driveChanged:
            return L("USB bellek değişmiş veya çıkarılmış. Hiçbir şey silinmedi, yeniden seç.",
                     "The USB drive changed or was removed. Nothing was erased; select it again.")
        case .driveBusy:
            return L("USB belleği başka bir uygulama kullanıyor. Bellekteki dosyaları kapatıp yeniden dene. Bellek silinmedi.",
                     "Another app is using the USB drive. Close its files and try again. The drive was not erased.")
        case .hasAnswerFile:
            return L("ISO'da zaten autounattend.xml var, Windows seçeneklerini kapat. Bellek silinmedi.",
                     "The ISO already has an autounattend.xml; turn off the Windows options. The drive was not erased.")
        case .volumeNotMounted:
            return L("Bellek silindi ama yeni birim açılamadı.", "The drive was erased but the new volume did not mount.")
        case .extraPartition:
            return L("Bellek silindi ama macOS'un eklediği EFI bölümü kaldırılamadı. MBR seçip yeniden dene.",
                     "The drive was erased, but the EFI partition added by macOS could not be removed. Select MBR and try again.")
        case .notBIOSBootable:
            return L("Bu Windows imajı Legacy BIOS ile açılmıyor. Hedef sistemi UEFI yap. Bellek silinmedi.",
                     "This Windows image cannot boot with a legacy BIOS. Set the target system to UEFI. The drive was not erased.")
        case .legacyBootFailed:
            return L("Bellek silindi ama Legacy açılış kodu yazılamadı. Yeniden dene ve sorulduğunda Mac parolanı gir.",
                     "The drive was erased, but the legacy boot code could not be written. Try again and enter your Mac password when asked.")
        case .accessDenied:
            return L("macOS belleğe yazma izni vermedi. Bellek silinmedi.",
                     "macOS did not give permission to write to the drive. It was not erased.")
        case .incompleteImage(let name):
            return L("ISO eksik görünüyor, \(name) yok. Yeniden indir. Bellek silinmedi.",
                     "The ISO looks incomplete: \(name) is missing. Download it again. The drive was not erased.")
        case .verificationFailed(let name):
            return L("Doğrulama başarısız: \(name). Bellek arızalı olabilir.",
                     "Verification failed: \(name). The drive may be faulty.")
        }
    }

    var drive: Drive? { drives.first { $0.id == selectedDrive } }

    init() {
        refresh()
        watchDisks()
    }

    func note(_ text: String) {
        log.append("\(Date().formatted(date: .omitted, time: .standard))  \(text)")
    }

    /// Debounced: plugging in one drive produces several events.
    func refresh() {
        pending?.cancel()
        let includeHardDrives = showHardDrives
        pending = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let result = await Task.detached {
                Result { try DriveScanner.scan(includeHardDrives: includeHardDrives) }
            }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let found):
                if found != drives || log.isEmpty {
                    note(L("\(found.count) aygıt bulundu", "\(found.count) devices found"))
                    for drive in found { note("  \(drive.id): \(drive.name), \(formatSize(drive.size))") }
                }
                drives = found
                links = Dictionary(uniqueKeysWithValues: found.compactMap { drive in
                    USBLink.of(disk: drive.id).map { (drive.id, $0) }
                })
                driveError = nil
            case .failure(let error):
                drives = []
                driveError = error.localizedDescription
                note(error.localizedDescription)
            }
            // Never preselect a drive: the choice of what gets erased is the user's.
            if drive == nil { selectedDrive = nil }
        }
    }

    private func watchDisks() {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return }
        self.session = session
        let context = Unmanaged.passUnretained(self).toOpaque()   // the model lives as long as the app
        let changed: DADiskAppearedCallback = { _, context in
            guard let context else { return }
            let model = Unmanaged<Model>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { model.refresh() }
        }
        DARegisterDiskAppearedCallback(session, nil, changed, context)
        DARegisterDiskDisappearedCallback(session, nil, changed, context)
        DASessionSetDispatchQueue(session, .main)
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["iso", "img"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL) {
        guard phase == nil else { return }
        outcome = nil
        cancelChecksum()
        checksum = nil
        imageURL = url
        image = nil
        imageError = nil
        inspecting = true
        options = WriteOptions()
        note(L("İnceleniyor: ", "Inspecting: ") + url.lastPathComponent)
        Task {
            let result = await Task.detached { Result { try ImageInspector.inspect(url) } }.value
            guard imageURL == url else { return }
            inspecting = false
            switch result {
            case .success(let info):
                image = info
                options.volumeLabel = WriteOptions.fatLabel(info.label)
                // Every published guide for ESXi uses MBR, so only Windows offers the choice.
                if info.kind != .windows { options.scheme = .mbr }
                if info.kind != .windows || !info.bootsBIOS { options.legacyBoot = false }
                note("  \(info.kind), \(formatSize(info.size)), BIOS: \(info.bootsBIOS), UEFI: \(info.bootsUEFI), hybrid: \(info.isHybrid)")
                if let size = info.installImageSize { note("  install image: \(formatSize(size))") }
            case .failure(let error):
                imageError = Self.imageMessage(error)
                note(imageError ?? "")
            }
        }
    }

    func computeChecksum() {
        sheet = .checksum
        guard let url = imageURL, checksum == nil, hashing == nil else { return }
        checksumProgress = 0
        hashing = Task {
            let work = Task.detached { [weak self] in
                var shown = 0.0
                return try Checksum.sha256(url) { value in
                    guard value - shown >= 0.01 else { return }
                    shown = value
                    Task { @MainActor in if self?.checksumProgress != nil { self?.checksumProgress = value } }
                }
            }
            let result = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            hashing = nil
            checksumProgress = nil
            switch result {
            case .success(let value):
                checksum = value
                note("SHA-256: \(value)")
            case .failure(let error):
                imageError = error.localizedDescription
                sheet = nil
            }
        }
    }

    func cancelChecksum() {
        hashing?.cancel()
        hashing = nil
        checksumProgress = nil
    }
}
