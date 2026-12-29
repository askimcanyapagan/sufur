<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/screenshot-dark.png">
  <img src="Resources/screenshot-light.png" width="330" align="right" alt="Sufur ana penceresi">
</picture>

<img src="Resources/logo.png" width="128" alt="Sufur logosu">

# Sufur

🌐 **[sufur.app](https://sufur.app/tr/)** · [English](README.md) | **Türkçe**

**Mac'inde önyüklenebilir USB bellek hazırla.** Windows, Windows Server, Linux ve VMware ESXi için tek, küçük, ücretsiz ve açık kaynaklı bir uygulama.

> [!WARNING]
> Yazma, seçilen USB belleği tamamen siler.

## Özellikler

- **Doğru yöntemi kendisi seçer.** Windows, Windows Server, Linux ve ESXi imajlarını, hazır disk imajlarını (`.img`) tanır.
- **Yazdığını doğrular.** Belleği yazdıktan sonra denetler; sorunu sunucunun başında değil, şimdi öğrenirsin.
- **Güvenli aygıt listesi.** Başlangıç diski ve dahili diskler hiç gösterilmez.
- **MBR veya GPT, UEFI veya Legacy BIOS.** Windows bellekleri için hazır ayarlar, bilgisayar başka bir şey isterse seçme imkânı.
- **Windows 11 seçenekleri.** TPM, Secure Boot ve RAM kontrollerini veya Microsoft hesabı zorunluluğunu atlayabilirsin.
- **Büyük Windows imajları.** 4 GB'tan büyük `install.wim` veya `install.esd` dosyasını kendisi böler, gerekirse önce dönüştürür; ayrıca bir şey kurman gerekmez.
- **Açık ilerleme bilgisi.** Yazma hızı, kalan süre, günlük, SHA-256 özeti ve yavaş USB bağlantısı uyarısı.
- **Sana uyar.** Türkçe ve İngilizce, açık ve koyu tema.
- **Gizliliğe saygılı.** Yalnızca yeni sürüme bakmak için, günde en fazla bir kez internete bağlanır. Bunu kapatabilirsin.

<br clear="right">

## Nelerle denendi

| İmaj | Otomatik testler | Gerçek ISO, sanal bilgisayarda açılış | Gerçek donanım |
| --- | --- | --- | --- |
| Windows 11 26H2 | ✅ | ✅ UEFI ve BIOS | ✅ Dell Vostro 3420 |
| Debian 13.8 netinst | ✅ | ✅ UEFI ve BIOS | ✅ Dell Vostro 3420 |
| Ubuntu Server 26.04.1 | ✅ | ✅ UEFI ve BIOS | ✅ HPE ProLiant ML30 Gen10 |
| Windows Server 2022 | ✅ | ✅ UEFI, sürüm seçme ekranına kadar; BIOS, ilk kurulum ekranına kadar | ✅ HPE ProLiant ML30 Gen10 |
| VMware ESXi 8.0 U3 (HPE) | ✅ | ✅ UEFI, kurulum programına kadar | ✅ HPE ProLiant DL380 Gen10 |
| VMware ESXi 8.0 U3 (Dell) | ✅ | ✅ UEFI, kurulum programına kadar | ✅ Dell PowerEdge R740 |

ESXi bellekleri yalnızca UEFI ile açılır. Windows ve Windows Server bellekleri UEFI ile, istersen eski BIOS (Legacy) ile de açılır; Legacy henüz gerçek bir bilgisayarda denenmedi.

<details>
<summary>Deneme ayrıntıları</summary>

- Dell Vostro 3420: MBR ve GPT belleklerden Windows 11 kuruldu ve USB olmadan açılıyor. Intel VMD açıktı, bu yüzden kurulumda Intel RST sürücüsünü yüklemek gerekti.
- Legacy BIOS: bellekler sanal bilgisayarda Windows kurulumunu başlattı; bu yolla baştan sona kurulum yapılmadı.
- Gerçek donanımdaki Windows Server denemesi önceki bir sürümle yapıldı.
- TPM / Secure Boot seçeneği: ikisi de olmayan sanal bilgisayarda Windows 11 26H2 kurulumu seçenek kapalıyken durdu, açıkken lisans ekranına geçti. RAM kontrolü ayrıca denenmedi.
- Microsoft hesabı seçeneği: Windows 11 Home 26H2 internetsiz bir sanal bilgisayara baştan sona kuruldu, yerel hesapla masaüstü açıldı.

</details>

Sufur'u başka bir bilgisayarda veya başka bir imajla mı denedin? [Nasıl gittiğini yaz](https://github.com/askimcanyapagan/sufur/issues).

## Kurulum

[Homebrew](https://brew.sh) ile:

```bash
brew install --cask askimcanyapagan/sufur/sufur
```

Veya elle:

1. [Sürümler sayfasından](https://github.com/askimcanyapagan/sufur/releases) `.dmg` dosyasını indir, aç ve Sufur'u Applications (Uygulamalar) klasörüne sürükle.
2. Sufur'u aç. macOS uygulamayı doğrulayamadığını söyler, çünkü Sufur ücretli Apple geliştirici sertifikasıyla imzalı değil. Bu mesajı kapat.
3. Sistem Ayarları > Gizlilik ve Güvenlik bölümünü aç, aşağı in ve Sufur'un yanındaki **Yine de Aç** düğmesine bas. Bu yalnızca bir kez gerekir.

Homebrew ile kurunca da macOS aynı izni isteyebilir. macOS 13 ve sonrasında, Apple silicon ve Intel Mac'lerde çalışır.

## Derleme

macOS 13+ ve Xcode Command Line Tools gerekir.

```bash
swift test
scripts/build-app.sh
open build/Sufur.app
```

## Windows lisansı ve markalar

Sufur, Windows'u veya başka bir işletim sistemini içermez ve indirmez; elindeki imajı sen seçersin. TPM, Secure Boot, RAM ve Microsoft hesabı kontrollerini atlayan seçenekler yalnızca kurulumu değiştirir. Windows'u etkinleştirmez ve lisansın yerini tutmaz. Microsoft, Windows 11 gereksinimlerini karşılamayan bilgisayarlara destek veya güncelleme vermeyebilir.

Sufur, Rufus'tan esinlenmiştir; Rufus projesiyle bağlantısı yoktur ve onun kodunu içermez. Windows, macOS, VMware ESXi, Rufus ve diğer adlar sahiplerine aittir. Sufur'un onlarla bağlantısı yoktur ve onlar tarafından onaylanmamıştır.

Linux için bir araç mı arıyorsun? [AnuthaDev/sufur](https://github.com/AnuthaDev/sufur) aynı adı taşıyan ayrı bir projedir, bu projeyle ilgisi yoktur.

## Projeyi destekle

Sufur ücretsizdir. Teşekkür etmek istersen [Projeyi Destekle](DONATE.tr.md) sayfasına bakabilirsin. ❤️

## Lisans

GPL-3.0, bkz. [LICENSE](LICENSE). Uygulama, Eric Biggers'ın [wimlib](https://wimlib.net) aracını içerir (GPL-3.0-or-later); `scripts/build-wimlib.sh` onu resmî kaynak kodundan derler.
