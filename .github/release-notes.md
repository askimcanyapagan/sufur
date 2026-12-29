<details>
<summary><b>🇹🇷 Türkçe için tıkla</b></summary>

Sufur ile Mac'inde önyüklenebilir Windows, Windows Server, Linux ve VMware ESXi USB belleği hazırla. macOS 13 ve sonrası, Apple silicon ve Intel.

### 1.0.1'deki yenilikler

- **Daha çok Windows imajı.** `install.wim` veya `install.esd` dosyası 4 GB'tan büyük ve "solid" sıkıştırılmış imajlar artık yazılıyor. Sufur bunları USB'yi silmeden önce dönüştürür; Mac'te boş yer ve birkaç dakika gerekir.
- **Yarım inmiş ISO'lar** artık bellek silinmeden önce fark ediliyor.
- **Meşgul USB bellekler** hemen hata vermek yerine birkaç kez yeniden deneniyor.
- Yazma bitmiş ama macOS belleği çıkaramamışsa Sufur artık başarısız demiyor, belleği senin çıkarmanı istiyor.

**Yazma, seçilen USB belleği tamamen siler.**

### Bilmekte fayda var

- Windows, Windows Server ve ESXi bellekleri yalnızca UEFI ile açılır.
- Windows 11, Windows Server, Debian, Ubuntu Server ve VMware ESXi ile Dell ve HPE marka gerçek donanımda denendi; [deneme tablosuna](https://github.com/askimcanyapagan/sufur/blob/main/README.tr.md#nelerle-denendi) bakabilirsin.

### Kurulum

1. Aşağıdaki `Sufur-….dmg` dosyasını indir, aç ve Sufur'u Applications (Uygulamalar) klasörüne sürükle.
2. Sufur'u aç. macOS uygulamayı doğrulayamadığını söyler, çünkü Sufur ücretli Apple geliştirici sertifikasıyla imzalı değil. Bu mesajı kapat.
3. Sistem Ayarları > Gizlilik ve Güvenlik bölümünü aç, aşağı in ve Sufur'un yanındaki **Yine de Aç** düğmesine bas. Bu yalnızca bir kez gerekir.

`SHA256SUMS.txt` özetleri içerir. `wimlib-….tar.gz` uygulamanın içindeki wimlib aracının kaynak kodudur, Sufur'u kullanmak için gerekmez.

</details>


Sufur makes bootable Windows, Windows Server, Linux and VMware ESXi USB drives on your Mac. For macOS 13 or later, Apple silicon and Intel.

## What's new in 1.0.1

- **More Windows images.** Images with a "solid" compressed `install.wim` or `install.esd` over 4 GB can now be written. Sufur converts them before erasing the drive, which needs free space on the Mac and a few minutes.
- **Incomplete ISO downloads** are now caught before the drive is erased.
- **Busy USB drives** are tried again a few times instead of failing at once.
- When writing has finished but macOS cannot eject the drive, Sufur no longer reports a failure and asks you to eject it yourself.

**Writing erases the selected USB drive completely.**

## Good to know

- Windows, Windows Server and ESXi drives boot with UEFI only.
- Tested on real hardware from Dell and HPE with Windows 11, Windows Server, Debian, Ubuntu Server and VMware ESXi; see the [test table](https://github.com/askimcanyapagan/sufur#tested-with).

## Install

1. Download the `Sufur-….dmg` file below, open it and drag Sufur to Applications.
2. Open Sufur. macOS says it cannot verify the app, because Sufur is not signed with a paid Apple developer certificate. Close that message.
3. Open System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Sufur. This is needed only once.

`SHA256SUMS.txt` lists the checksums. `wimlib-….tar.gz` is the source code of the wimlib tool included in the app; you do not need it to use Sufur.
