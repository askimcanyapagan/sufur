import SufurCore
import SwiftUI

@main
struct SufurApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        Window("Sufur \(appVersion)", id: "main") {
            ContentView(model: model)
                .onOpenURL { model.open($0) }
                .onAppear {
                    delegate.model = model
                    model.checkDaily()
                }
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: Model?

    func applicationWillFinishLaunching(_ notification: Notification) { Theme.applySaved() }

    /// Quitting halfway would leave an unusable drive, so it has to be cancelled first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model?.phase != nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("Yazma işlemi sürüyor", "Writing is in progress")
        alert.informativeText = L("Çıkmadan önce işlemi iptal et veya bitmesini bekle.",
                                  "Cancel it or wait for it to finish before quitting.")
        alert.runModal()
        return .terminateCancel
    }
}

let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

/// Opens the project's donation page in the browser. Sufur is free; nothing depends on donating.
/// The page lists the platforms, so they can change without an app update.
struct SupportButton: View {
    /// Without it SwiftUI sees no change when the language is switched and keeps the old text.
    let language: Language

    static var page: URL {
        URL(string: "https://github.com/askimcanyapagan/sufur/blob/main/" + L("DONATE.tr.md", "DONATE.md"))!
    }

    var body: some View {
        Button { NSWorkspace.shared.open(Self.page) } label: {
            HStack(spacing: 5) {
                Image(systemName: "heart.fill").foregroundColor(.pink)
                Text(L("Projeyi Destekle", "Support the Project")).lineLimit(1).fixedSize()
            }
        }
        .buttonStyle(.plain)
        .help(L("Bağış sayfasını tarayıcıda açar. Sufur ücretsizdir, bağış isteğe bağlıdır.",
                "Opens the donation page in your browser. Sufur is free; donating is optional."))
    }
}

/// The blues of the logo.
enum Brand {
    static let blue = Color(red: 0.11, green: 0.42, blue: 0.94)
    static let sky = Color(red: 0.27, green: 0.71, blue: 1)
    /// For symbols and text: the logo blue is too dim on a dark window.
    static let symbol = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.36, green: 0.68, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0.09, green: 0.38, blue: 0.88, alpha: 1)
    })
    /// Read from the app itself: the system's icon cache can lag behind an update.
    static let logo = Bundle.main.image(forResource: "Sufur") ?? NSApp.applicationIconImage ?? NSImage()
    static let gradient = LinearGradient(colors: [sky, blue], startPoint: .leading, endPoint: .trailing)
}

struct ContentView: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var colorScheme

    private var usesFAT32: Bool {
        if case .fat32 = model.image?.method { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            banner
            VStack(alignment: .leading, spacing: 14) {
                if let version = model.newVersion { updateNotice(version) }
                card(L("Sürücü Özellikleri", "Drive Properties"), "externaldrive.fill") { driveSection }
                    .disabled(model.phase != nil)
                card(L("Biçimlendirme Seçenekleri", "Format Options"), "slider.horizontal.3") { formatSection }
                    .disabled(model.phase != nil)
                statusSection
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
            Divider()
            HStack {
                Text(L("\(model.drives.count) aygıt bulundu",
                       model.drives.count == 1 ? "1 device found" : "\(model.drives.count) devices found"))
                Spacer()
            }
            .font(.caption).foregroundColor(.secondary)
            .padding(.horizontal, 20).padding(.vertical, 7)
        }
        .frame(width: 460)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            model.open(url)
            return true
        } isTargeted: { model.dropTargeted = $0 }
        .overlay {
            if model.dropTargeted {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Brand.blue, lineWidth: 3).padding(3)
                    .allowsHitTesting(false)
            }
        }
        .alert(L("USB bellek tamamen silinecek", "The USB drive will be erased"),
               isPresented: $model.confirming, presenting: model.drive) { drive in
            Button(L("Sil ve yaz", "Erase and write"), role: .destructive) { model.startWriting(to: drive) }
            Button(L("Vazgeç", "Cancel"), role: .cancel) {}
        } message: { drive in
            Text(eraseWarning(drive))
        }
        .sheet(item: $model.sheet) { SheetView(model: model, sheet: $0) }
    }

    // MARK: Sections

    private var banner: some View {
        HStack(spacing: 12) {
            Image(nsImage: Brand.logo).resizable().frame(width: 52, height: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Sufur").font(.title2.weight(.bold))
                Text(L("Önyüklenebilir USB hazırlayıcı", "Bootable USB creator"))
                    .font(.callout).foregroundColor(.secondary)
            }
            Spacer()
            HStack(spacing: 14) {
                icon("globe", L("Switch to English", "Türkçeye geç")) {
                    model.language = model.language == .tr ? .en : .tr
                }
                icon(colorScheme == .dark ? "sun.max" : "moon",
                     colorScheme == .dark ? L("Açık temaya geç", "Switch to light mode")
                                          : L("Koyu temaya geç", "Switch to dark mode")) {
                    Theme.set(dark: colorScheme != .dark)
                }
                icon("arrow.triangle.2.circlepath", L("Güncellemeleri denetle", "Check for updates")) {
                    model.checkForUpdate()
                }
                icon("list.bullet.rectangle", L("Günlük", "Log")) { model.sheet = .log }
                icon("info.circle", L("Sufur hakkında", "About Sufur")) { model.sheet = .about }
            }
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 12)
    }

    private func updateNotice(_ version: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill").foregroundColor(Brand.symbol)
            Text(L("Yeni sürüm var: \(version)", "New version available: \(version)"))
            Spacer()
            Button(L("İndir", "Download")) { NSWorkspace.shared.open(UpdateCheck.releasesPage) }
            Button { model.newVersion = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help(L("Bildirimi kapat", "Close this notice"))
                .accessibilityLabel(L("Bildirimi kapat", "Close this notice"))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Brand.symbol.opacity(0.12)))
    }

    @ViewBuilder private var driveSection: some View {
        field(L("Aygıt", "Device")) {
            Picker(L("Aygıt", "Device"), selection: $model.selectedDrive) {
                Text(model.drives.isEmpty ? L("USB bellek bulunamadı", "No USB drive found")
                                          : L("USB bellek seç", "Select a USB drive")).tag(String?.none)
                ForEach(model.drives) { Text(title($0)).tag(Optional($0.id)) }
            }
            .labelsHidden()
        }
        if let drive = model.drive, !drive.volumes.isEmpty {
            warning(L("Bu bellekte şunlar var: \(drive.volumes.joined(separator: ", ")). Yazma işlemi hepsini silecek.",
                      "This drive contains: \(drive.volumes.joined(separator: ", ")). Writing will erase all of it."))
        }
        if let drive = model.drive, model.links[drive.id]?.isHeldBack == true {
            warning(L("Bu bellek USB 3 destekliyor gibi görünüyor ama USB 2.0 hızında bağlı. Başka bir port, adaptör veya kablo dene.",
                      "This drive seems to support USB 3 but is connected at USB 2.0 speed. Try another port, adapter or cable."))
        }
        if let error = model.driveError { warning(error) }

        field(L("Önyükleme seçimi", "Boot selection")) {
            HStack(spacing: 10) {
                box(model.imageURL?.lastPathComponent
                    ?? L("ISO imajı (seç veya buraya sürükle)", "ISO image (select or drop here)"))
                    .help(model.imageURL?.path ?? "")
                Button { model.computeChecksum() } label: { Image(systemName: "checkmark.circle").font(.title3) }
                    .buttonStyle(.borderless)
                    .disabled(model.image == nil)
                    .help(L("SHA-256 özetini hesapla", "Compute the SHA-256 checksum"))
                    .accessibilityLabel(L("SHA-256 özetini hesapla", "Compute the SHA-256 checksum"))
                Button { model.chooseImage() } label: { Text(L("SEÇ", "SELECT")).frame(width: 70) }
                    .disabled(model.inspecting)
            }
        }
        if let error = model.imageError { warning(error) }
        if model.image?.method == .unsupported {
            warning(L("Bu imajın USB'den önyüklenmesi desteklenmiyor.", "Booting this image from USB is not supported."))
        }

        if usesFAT32, model.image?.kind == .windows, model.image?.isWindowsServer == false {
            field(L("Windows seçenekleri", "Windows options")) {
                Toggle(L("Windows 11'in TPM, Secure Boot ve RAM kontrollerini atla",
                         "Skip Windows 11's TPM, Secure Boot and RAM checks"),
                       isOn: $model.options.bypassRequirements)
                Toggle(L("Microsoft hesabı zorunluluğunu atla", "Skip the Microsoft account requirement"),
                       isOn: $model.options.skipMicrosoftAccount)
                    .help(L("Yerel hesabı Windows kurulumunda kendin oluşturursun. Kurulum sırasında internete bağlanma.",
                            "You create a local account yourself in Windows Setup. Stay offline during setup."))
            }
        }
        HStack(alignment: .top, spacing: 16) {
            field(L("Bölüm düzeni", "Partition scheme")) {
                if usesFAT32, model.image?.kind == .windows {
                    Picker(L("Bölüm düzeni", "Partition scheme"), selection: $model.options.scheme) {
                        ForEach(WriteOptions.PartitionScheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                } else { box(usesFAT32 ? "MBR" : fromImage) }
            }
            field(L("Hedef sistem", "Target system")) {
                if usesFAT32, model.image?.kind == .windows, model.image?.bootsBIOS == true {
                    Picker(L("Hedef sistem", "Target system"), selection: $model.options.legacyBoot) {
                        Text("UEFI").tag(false)
                        Text(L("Legacy BIOS veya UEFI", "Legacy BIOS or UEFI")).tag(true)
                    }
                    .labelsHidden()
                    .help(L("Legacy BIOS, MBR gerektirir ve Mac parolanı ister.",
                            "Legacy BIOS needs MBR and asks for your Mac password."))
                } else { box(target) }
            }
        }
        if usesFAT32, model.image?.kind == .windows {
            Text(L("Bu yalnızca USB belleğin düzenidir, Windows'un kurulacağı diski etkilemez. Emin değilsen MBR'de bırak.",
                   "This is the layout of the USB drive only, not of the disk Windows is installed on. If unsure, keep MBR."))
                .font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        disclosure(L("Gelişmiş sürücü özellikleri", "Advanced drive properties"), $model.showAdvancedDrive)
        if model.showAdvancedDrive {
            HStack {
                Toggle(L("Harici HDD ve SSD'leri de göster", "Also show external hard drives and SSDs"),
                       isOn: $model.showHardDrives)
                Spacer()
                Button(L("Yenile", "Refresh")) { model.refresh() }
            }
        }
    }

    @ViewBuilder private var formatSection: some View {
        HStack(alignment: .top, spacing: 16) {
            field(L("Birim etiketi", "Volume label")) {
                if usesFAT32 {
                    TextField(L("Birim etiketi", "Volume label"), text: Binding(
                        get: { model.options.volumeLabel },
                        set: { model.options.volumeLabel = WriteOptions.fatLabel($0) }))
                        .labelsHidden().textFieldStyle(.roundedBorder)
                } else { box(model.image?.label ?? "") }
            }
            field(L("Dosya sistemi", "File system")) { box(usesFAT32 ? "FAT32" : fromImage) }
        }
        if model.image != nil, model.image?.method != .unsupported {
            Toggle(L("Yazdıktan sonra doğrula (önerilir)", "Verify after writing (recommended)"),
                   isOn: $model.options.verify)
        }
        disclosure(L("İmaj ayrıntıları", "Image details"), $model.showAdvancedFormat)
        if model.showAdvancedFormat {
            if let image = model.image {
                row(L("Tür", "Type"), kind(image))
                row(L("Boyut", "Size"), formatSize(image.size))
                if !image.editions.isEmpty {
                    row(L("Sürümler", "Editions"), "\(image.editions.count)")
                        .help(image.editions.joined(separator: "\n"))
                }
                row(L("Yazma yöntemi", "Write method"), method(image))
            } else {
                Text(L("Henüz ISO seçilmedi.", "No ISO selected yet.")).foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder private var statusSection: some View {
        HStack(spacing: 7) {
            if let symbol = statusSymbol { Image(systemName: symbol) }
            Text(status)
        }
        .font(.body.weight(.medium))
        .foregroundColor(statusColor)
        .frame(maxWidth: .infinity).padding(.vertical, 9)
        .background(alignment: .leading) {
            GeometryReader { area in
                (model.phase == nil ? statusColor : Color.secondary).opacity(0.13)
                Brand.gradient.opacity(0.55)
                    .frame(width: area.size.width * (model.phase == nil ? 0 : model.writeProgress))
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        if model.phase != nil, let speed = model.writeSpeed {
            HStack {
                Text(L("Hız: ", "Speed: ") + formatSize(Int64(speed)) + L("/sn", "/s"))
                Spacer()
                if let left = model.secondsLeft {
                    Text(L("Bu adım için kalan: ", "Left for this step: ") + formatTime(left))
                }
            }
            .font(.caption).foregroundColor(.secondary)
        }
        if case .failure(let message) = model.outcome { warning(message) }
        HStack(spacing: 10) {
            SupportButton(language: model.language)
            Spacer()
            if model.phase == nil {
                Button { NSApp.terminate(nil) } label: { Text(L("KAPAT", "CLOSE")).frame(width: 66) }
            } else {
                Button { model.cancelWriting() } label: { Text(L("İPTAL", "CANCEL")).frame(width: 66) }
            }
            Button { model.confirming = true } label: {
                Text(L("BAŞLAT", "START")).fontWeight(.semibold).frame(width: 92)
                    .foregroundColor(model.canStart ? .white : .secondary)
            }
            .buttonStyle(.borderedProminent)
            // Only here: on newer systems a tint also colours the text of ordinary buttons,
            // and a disabled prominent button keeps its full colour.
            .tint(model.canStart ? Brand.blue : .gray.opacity(0.35))
            .disabled(!model.canStart)
        }
        .controlSize(.large)
    }

    /// Colour and symbol only repeat what the status text says.
    private var statusColor: Color {
        if model.phase != nil { return .primary }
        switch model.outcome {
        case .success?, .successStillInUse?: return .green
        case .cancelled?: return .orange
        case .failure?: return .red
        case nil: return model.canStart ? Brand.symbol : .secondary
        }
    }

    private var statusSymbol: String? {
        if model.phase != nil { return nil }
        switch model.outcome {
        case .success?, .successStillInUse?: return "checkmark.circle.fill"
        case .cancelled?: return "exclamationmark.circle.fill"
        case .failure?: return "xmark.octagon.fill"
        case nil: return model.canStart ? "checkmark.circle" : nil
        }
    }

    // MARK: Text

    /// Raw copies take their layout from the image itself.
    private var fromImage: String {
        model.image?.method == .raw ? L("İmajdan alınır", "Set by the image") : ""
    }

    private var target: String {
        guard let image = model.image else { return "" }
        if usesFAT32 { return "UEFI" }
        guard image.method == .raw else { return "" }
        switch (image.bootsBIOS, image.bootsUEFI) {
        case (true, true): return L("BIOS veya UEFI", "BIOS or UEFI")
        case (true, false): return "BIOS"
        case (false, true): return "UEFI"
        case (false, false): return L("Bilinmiyor", "Unknown")
        }
    }

    private var status: String {
        if let phase = model.phase {
            let percent = " %\(Int(model.writeProgress * 100))"
            switch phase {
            case .preparing: return L("Hazırlanıyor…", "Preparing…")
            case .converting: return L("Windows imajı dönüştürülüyor", "Converting the Windows image") + percent
            case .erasing: return L("Biçimlendiriliyor…", "Formatting…")
            case .copying: return L("Dosyalar kopyalanıyor", "Copying files") + percent
            case .splitting: return L("install.wim bölünüyor", "Splitting install.wim") + percent
            case .verifying: return L("Doğrulanıyor", "Verifying") + percent
            }
        }
        switch model.outcome {
        case .success?: return L("TAMAMLANDI, belleği çıkarabilirsin", "DONE, you can remove the drive")
        case .successStillInUse?: return L("TAMAMLANDI, çıkarmadan önce Finder'dan çıkart",
                                           "DONE, eject it in Finder before unplugging")
        case .cancelled?: return L("İptal edildi, bellek kullanılabilir durumda olmayabilir",
                                   "Cancelled, the drive may not be usable")
        case .failure?: return L("BAŞARISIZ", "FAILED")
        case nil: break
        }
        if model.inspecting { return L("ISO inceleniyor…", "Inspecting ISO…") }
        guard let image = model.image else { return L("ISO seçilmesi bekleniyor", "Waiting for an ISO") }
        if image.method == .unsupported { return L("Desteklenmeyen imaj", "Unsupported image") }
        guard let drive = model.drive else { return L("USB bellek seçilmesi bekleniyor", "Waiting for a USB drive") }
        if image.size > drive.size { return L("USB bellek bu ISO için küçük", "The USB drive is too small") }
        return L("HAZIR", "READY")
    }

    /// Built step by step: as one expression it is too slow to type-check for older compilers.
    private func eraseWarning(_ drive: Drive) -> String {
        var parts = ["\(title(drive))\n\(drive.name)"]
        parts.append(L("Bu bellekteki her şey kalıcı olarak silinecek. Geri alınamaz.",
                       "Everything on this drive will be permanently erased. This cannot be undone."))
        if model.image?.method == .raw {
            parts.append(L("macOS yönetici parolanı isteyecek. Parolayı Sufur görmez.",
                           "macOS will ask for an administrator password. Sufur never sees it."))
        }
        return parts.joined(separator: "\n\n")
    }

    private func title(_ drive: Drive) -> String {
        let volumes = drive.volumes.isEmpty ? drive.name : drive.volumes.joined(separator: ", ")
        return "\(volumes) (\(drive.id)) [\(formatSize(drive.size))]"
    }

    private func kind(_ image: ImageInfo) -> String {
        switch image.kind {
        case .windows: return image.isWindowsServer ? "Windows Server" : "Windows"
        case .esxi: return "VMware ESXi"
        case .linux: return "Linux"
        case .other: return L("Tanınmadı", "Not recognised")
        }
    }

    private func method(_ image: ImageInfo) -> String {
        switch image.method {
        case .raw: return L("Doğrudan yazma (DD)", "Raw copy (DD)")
        case .fat32(true): return L("Dosya kopyalama, install.wim bölünecek", "File copy, install.wim will be split")
        case .fat32(false): return L("Dosya kopyalama", "File copy")
        case .unsupported: return "—"
        }
    }

    // MARK: Building blocks

    private func card<Content: View>(_ title: String, _ symbol: String,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundColor(Brand.symbol)
                Text(title).font(.headline)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout).foregroundColor(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A read-only value drawn as a field.
    private func box(_ text: String) -> some View {
        Text(text.isEmpty ? " " : text)
            .lineLimit(1).truncationMode(.middle)
            .foregroundColor(.primary.opacity(0.75))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.12)))
    }

    private func disclosure(_ title: String, _ open: Binding<Bool>) -> some View {
        Button { open.wrappedValue.toggle() } label: {
            Label(title, systemImage: open.wrappedValue ? "chevron.up" : "chevron.down")
        }
        .buttonStyle(.plain)
    }

    private func icon(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title3).foregroundColor(Brand.symbol) }
            .buttonStyle(.borderless).help(help).accessibilityLabel(help)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundColor(.secondary)
            Spacer()
            Text(value)
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .foregroundColor(.orange).font(.callout)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SheetView: View {
    @ObservedObject var model: Model
    let sheet: Model.Sheet

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch sheet {
            case .about:
                HStack(spacing: 14) {
                    Image(nsImage: Brand.logo).resizable().frame(width: 72, height: 72)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sufur").font(.title.weight(.bold))
                        Text(L("Sürüm ", "Version ") + appVersion).foregroundColor(.secondary)
                    }
                }
                Text(L("macOS için açık kaynaklı, önyüklenebilir USB aracı. Rufus'tan esinlenmiştir, Rufus projesiyle bağlantısı yoktur. Lisans: GPL-3.0.\n\nwimlib (Eric Biggers, GPL-3.0) içerir: wimlib.net",
                       "An open-source bootable USB tool for macOS. Inspired by Rufus, not affiliated with it. License: GPL-3.0.\n\nIncludes wimlib by Eric Biggers (GPL-3.0): wimlib.net"))
                    .fixedSize(horizontal: false, vertical: true)
            case .log:
                Text(L("Günlük", "Log")).font(.title2.weight(.semibold))
                ScrollView {
                    Text(model.log.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 220)
            case .update:
                Text(L("Güncelleme", "Update")).font(.title2.weight(.semibold))
                updateStatus
                Toggle(L("Günde bir kez kendiliğinden denetle", "Check automatically once a day"),
                       isOn: $model.checksDaily)
            case .checksum:
                Text("SHA-256").font(.title2.weight(.semibold))
                if let checksum = model.checksum {
                    // One line: wrapping would draw a hyphen that is not part of the value.
                    Text(checksum).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .lineLimit(1).fixedSize()
                    Text(L("ISO'yu indirdiğin sitedeki değerle karşılaştır.",
                           "Compare it with the value on the site you downloaded the ISO from."))
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    ProgressView(value: model.checksumProgress ?? 0)
                }
            }
            HStack {
                if sheet == .about { SupportButton(language: model.language) }
                Spacer()
                if sheet == .update, model.update != .checking, model.update != .current {
                    Button(L("İndirme sayfasını aç", "Open download page")) {
                        NSWorkspace.shared.open(UpdateCheck.releasesPage)
                    }
                }
                Button(L("Kapat", "Close")) {
                    if sheet == .checksum { model.cancelChecksum() }
                    model.sheet = nil
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: sheet == .checksum ? nil : 420)   // the checksum needs one long line
    }

    @ViewBuilder private var updateStatus: some View {
        switch model.update {
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("Denetleniyor…", "Checking…"))
            }
        case .current:
            Label(L("Sufur güncel (\(appVersion)).", "Sufur is up to date (\(appVersion))."),
                  systemImage: "checkmark.circle.fill").foregroundColor(.green)
        case .available(let version):
            Text(L("Yeni sürüm var: \(version). Sende \(appVersion) yüklü.",
                   "A new version is available: \(version). You have \(appVersion)."))
            Text(L("Yeni .dmg dosyasını indirip Sufur'u Uygulamalar klasörüne yeniden sürükle.",
                   "Download the new .dmg file and drag Sufur to Applications again."))
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        case .failed:
            Label(L("Güncelleme denetlenemedi. İnternet bağlantını kontrol et veya daha sonra tekrar dene.",
                    "Could not check for updates. Check your internet connection or try again later."),
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }
}
