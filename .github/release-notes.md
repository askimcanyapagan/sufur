<details>
<summary><b>🇹🇷 Türkçe için tıkla</b></summary>

Sufur'un herkese açık ilk sürümü: Mac'inde önyüklenebilir Windows, Windows Server, Linux ve VMware ESXi USB belleği hazırla. macOS 13 ve sonrası, Apple silicon ve Intel.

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


The first public release of Sufur: make bootable Windows, Windows Server, Linux and VMware ESXi USB drives on your Mac. For macOS 13 or later, Apple silicon and Intel.

**Writing erases the selected USB drive completely.**

## Good to know

- Windows, Windows Server and ESXi drives boot with UEFI only.
- Tested on real hardware from Dell and HPE with Windows 11, Windows Server, Debian, Ubuntu Server and VMware ESXi; see the [test table](https://github.com/askimcanyapagan/sufur#tested-with).

## Install

1. Download the `Sufur-….dmg` file below, open it and drag Sufur to Applications.
2. Open Sufur. macOS says it cannot verify the app, because Sufur is not signed with a paid Apple developer certificate. Close that message.
3. Open System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Sufur. This is needed only once.

`SHA256SUMS.txt` lists the checksums. `wimlib-….tar.gz` is the source code of the wimlib tool included in the app; you do not need it to use Sufur.
