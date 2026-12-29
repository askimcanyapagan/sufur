<details>
<summary><b>🇹🇷 Türkçe için tıkla</b></summary>

Sufur ile Mac'inde önyüklenebilir Windows, Windows Server, Linux ve VMware ESXi USB belleği hazırla. macOS 13 ve sonrası, Apple silicon ve Intel.

### 1.0.2'de düzelen önemli hata

**1.0.0 veya 1.0.1 ile Windows ya da Windows Server belleği hazırladıysan lütfen oku.** Bölüm düzeni GPT iken (varsayılan buydu) macOS belleğe gizli bir EFI bölümü ekliyor. Windows kurulumu yeni sistemin açılış dosyalarını bu bölüme yazabiliyordu. O zaman Windows yalnızca USB takılıyken açılıyor, bellek çıkarılınca bilgisayar "No bootable device" benzeri bir hata veriyor.

- **Hazırladığın kurulum belleği:** kullanmadan önce 1.0.2 ile yeniden yaz.
- **Kurduğun Windows USB olmadan açılıyorsa:** bir şey yapman gerekmez.
- **Yalnızca USB takılıyken açılıyorsa:** belleği silme, açılış dosyaları onun içinde. Verilerini yedekle ve Windows'u 1.0.2 ile hazırlanmış bir bellekten yeniden kur.
- Linux ve ESXi bellekleri ile MBR seçilerek hazırlanan bellekler etkilenmez.

Sufur artık Windows belleklerini her zaman MBR ve tek bölümle hazırlıyor, bölüm düzeni seçeneği kalktı. Yeni düzenle Dell Vostro 3420'ye Windows 11 kuruldu ve Windows bellek çıkarıldıktan sonra açıldı. Başka bilgisayarlarda henüz denenmedi; bellekten açılmayan bir bilgisayar görürsen [bize yaz](https://github.com/askimcanyapagan/sufur/issues).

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

## Important fix in 1.0.2

**Please read this if you made a Windows or Windows Server drive with 1.0.0 or 1.0.1.** With the GPT partition scheme, which was the default, macOS adds a hidden EFI partition to the drive. Windows Setup could put the boot files of the new system there. Windows then starts only while the USB drive is plugged in, and without it the computer reports something like "No bootable device".

- **An installation drive you made:** write it again with 1.0.2 before using it.
- **Windows you installed starts without the USB drive:** nothing to do.
- **It starts only with the USB drive plugged in:** do not erase the drive, because it holds the boot files. Back up your data and reinstall Windows from a drive made with 1.0.2.
- Linux and ESXi drives, and drives made with MBR selected, are not affected.

Sufur now always makes Windows drives with MBR and a single partition, and the partition scheme choice is gone. With the new layout, Windows 11 was installed on a Dell Vostro 3420 and started after the drive was removed. It has not been tried on other computers yet; if one does not start from the drive, [tell us](https://github.com/askimcanyapagan/sufur/issues).

**Writing erases the selected USB drive completely.**

## Good to know

- Windows, Windows Server and ESXi drives boot with UEFI only.
- Tested on real hardware from Dell and HPE with Windows 11, Windows Server, Debian, Ubuntu Server and VMware ESXi; see the [test table](https://github.com/askimcanyapagan/sufur#tested-with).

## Install

1. Download the `Sufur-….dmg` file below, open it and drag Sufur to Applications.
2. Open Sufur. macOS says it cannot verify the app, because Sufur is not signed with a paid Apple developer certificate. Close that message.
3. Open System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Sufur. This is needed only once.

`SHA256SUMS.txt` lists the checksums. `wimlib-….tar.gz` is the source code of the wimlib tool included in the app; you do not need it to use Sufur.
