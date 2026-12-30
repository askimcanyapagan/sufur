<details>
<summary><b>🇹🇷 Türkçe için tıkla</b></summary>

Sufur ile Mac'inde önyüklenebilir Windows, Windows Server, Linux ve VMware ESXi USB belleği hazırla. macOS 13 ve sonrası, Apple silicon ve Intel.

### 1.1.1'deki yenilikler

Bu bir güvenlik güncellemesi, herkese öneririz.

- **Kötü niyetli Windows imajları.** Özel hazırlanmış bir imaj Sufur'u çökertebiliyor, belleği doldurabiliyor ya da Mac'indeki bir dosyayı okutabiliyordu. Artık böyle bir sürüm listesi reddediliyor.
- **Mac'teki diğer programlara karşı koruma.** macOS'un "hardened runtime" koruması açıldı. Başka bir program artık Sufur'un içine kolayca kod sokamaz.

Bu açıkları kendi güvenlik incelememizde bulduk; kötüye kullanıldığına dair bir bilgimiz yok. Hazırladığın bellekleri yeniden yazman gerekmez. ISO dosyalarını yine de yalnızca resmî kaynaklardan indir.

GPT ve Legacy BIOS seçenekleri [1.1.0](https://github.com/askimcanyapagan/sufur/releases/tag/v1.1.0) ile geldi. Legacy BIOS açılışı yalnızca sanal bilgisayarda denendi. 1.1.1'in kendisi otomatik testlerle ve sanal bir diske yazılarak denendi, gerçek bir USB bellekle henüz denenmedi.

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

## What's new in 1.1.1

This is a security update, recommended for everyone.

- **Malicious Windows images.** A specially made image could crash Sufur, fill the memory or make it read a file on your Mac. Such an edition list is now refused.
- **Protection from other programs on the Mac.** The macOS hardened runtime is now on, so another program can no longer easily load its code into Sufur.

We found these in our own security review and know of no misuse. Drives you already made do not need to be written again. Still, download ISO files only from official sources.

GPT and legacy BIOS came with [1.1.0](https://github.com/askimcanyapagan/sufur/releases/tag/v1.1.0). Legacy BIOS boot was tested only in a virtual machine. 1.1.1 itself was tested with the automatic tests and by writing to a virtual disk, not yet with a real USB drive.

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
