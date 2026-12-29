<details>
<summary><b>🇹🇷 Türkçe için tıkla</b></summary>

Sufur ile Mac'inde önyüklenebilir Windows, Windows Server, Linux ve VMware ESXi USB belleği hazırla. macOS 13 ve sonrası, Apple silicon ve Intel.

### 1.1.0'daki yenilikler

- **GPT geri döndü, bu kez güvenli.** Windows belleklerinde MBR ve GPT arasında seçim yapabilirsin. Sufur, macOS'un GPT belleklere eklediği gizli EFI bölümünü artık siliyor.
- **Legacy BIOS.** Windows ve Windows Server bellekleri istersen UEFI'si olmayan bilgisayarlarda da açılır. "Hedef sistem"den **Legacy BIOS veya UEFI**'yi seç. Bu seçenek MBR kullanır ve Mac parolanı ister.
- Emin değilsen hazır gelen ayarları değiştirme: MBR ve UEFI.

Denenenler: MBR ve GPT belleklerle Dell Vostro 3420'ye Windows 11 kuruldu, Windows bellek çıkarıldıktan sonra açıldı. **Legacy BIOS açılışı yalnızca sanal bilgisayarda, kurulum ekranına kadar denendi**; gerçek bir bilgisayarda denersen [nasıl gittiğini yaz](https://github.com/askimcanyapagan/sufur/issues).

### 1.0.0 veya 1.0.1 ile Windows belleği hazırladıysan

Bu sürümlerde GPT bellekle kurulan Windows'un açılış dosyaları bellekteki gizli EFI bölümüne yazılabiliyordu. O Windows yalnızca USB takılıyken açılır.

- **Hazırladığın kurulum belleğini** kullanmadan önce yeniden yaz.
- **Kurduğun Windows USB olmadan açılıyorsa** bir şey yapman gerekmez.
- **Yalnızca USB takılıyken açılıyorsa** belleği silme. Verilerini yedekle ve Windows'u yeni hazırlanmış bir bellekten yeniden kur.

**Yazma, seçilen USB belleği tamamen siler.**

### Bilmekte fayda var

- ESXi bellekleri yalnızca UEFI ile açılır. Windows ve Windows Server'da Legacy BIOS seçilebilir.
- Windows 11, Windows Server, Debian, Ubuntu Server ve VMware ESXi ile Dell ve HPE marka gerçek donanımda denendi; [deneme tablosuna](https://github.com/askimcanyapagan/sufur/blob/main/README.tr.md#nelerle-denendi) bakabilirsin.

### Kurulum

1. Aşağıdaki `Sufur-….dmg` dosyasını indir, aç ve Sufur'u Applications (Uygulamalar) klasörüne sürükle.
2. Sufur'u aç. macOS uygulamayı doğrulayamadığını söyler, çünkü Sufur ücretli Apple geliştirici sertifikasıyla imzalı değil. Bu mesajı kapat.
3. Sistem Ayarları > Gizlilik ve Güvenlik bölümünü aç, aşağı in ve Sufur'un yanındaki **Yine de Aç** düğmesine bas. Bu yalnızca bir kez gerekir.

`SHA256SUMS.txt` özetleri içerir. `wimlib-….tar.gz` uygulamanın içindeki wimlib aracının kaynak kodudur, Sufur'u kullanmak için gerekmez.

</details>


Sufur makes bootable Windows, Windows Server, Linux and VMware ESXi USB drives on your Mac. For macOS 13 or later, Apple silicon and Intel.

## What's new in 1.1.0

- **GPT is back, safely this time.** Choose between MBR and GPT for Windows drives. Sufur now removes the hidden EFI partition that macOS adds to GPT drives.
- **Legacy BIOS.** Windows and Windows Server drives can also start on computers without UEFI. Set "Target system" to **Legacy BIOS or UEFI**. This uses MBR and asks for your Mac password.
- If unsure, keep the defaults: MBR and UEFI.

What was tested: Windows 11 was installed on a Dell Vostro 3420 from an MBR and from a GPT drive, and started after the drive was removed. **Legacy BIOS boot was tested only in a virtual machine, up to the setup screen**; if you try it on a real computer, [tell us how it went](https://github.com/askimcanyapagan/sufur/issues).

## If you made a Windows drive with 1.0.0 or 1.0.1

With a GPT drive made by these versions, Windows Setup could put the boot files of the new system on a hidden EFI partition of the USB drive. That Windows starts only while the drive is plugged in.

- **An installation drive you made:** write it again before using it.
- **Windows you installed starts without the USB drive:** nothing to do.
- **It starts only with the USB drive plugged in:** do not erase the drive. Back up your data and reinstall Windows from a newly made drive.

**Writing erases the selected USB drive completely.**

## Good to know

- ESXi drives boot with UEFI only. For Windows and Windows Server, legacy BIOS is an option.
- Tested on real hardware from Dell and HPE with Windows 11, Windows Server, Debian, Ubuntu Server and VMware ESXi; see the [test table](https://github.com/askimcanyapagan/sufur#tested-with).

## Install

1. Download the `Sufur-….dmg` file below, open it and drag Sufur to Applications.
2. Open Sufur. macOS says it cannot verify the app, because Sufur is not signed with a paid Apple developer certificate. Close that message.
3. Open System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Sufur. This is needed only once.

`SHA256SUMS.txt` lists the checksums. `wimlib-….tar.gz` is the source code of the wimlib tool included in the app; you do not need it to use Sufur.
