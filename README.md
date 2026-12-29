<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/screenshot-dark.png">
  <img src="Resources/screenshot-light.png" width="330" align="right" alt="Sufur main window">
</picture>

<img src="Resources/logo.png" width="128" alt="Sufur logo">

# Sufur

🌐 **[sufur.app](https://sufur.app)** · **English** | [Türkçe](README.tr.md)

**Make bootable USB drives on your Mac.** Windows, Windows Server, Linux and VMware ESXi, in one small, free and open-source app.

> [!WARNING]
> Writing erases the selected USB drive completely.

## Features

- **Picks the right method for you.** Recognises Windows, Windows Server, Linux and ESXi images, and ready-made disk images (`.img`).
- **Verifies what it wrote.** Checks the drive after writing, so you find out now and not in front of the server.
- **Safe drive list.** The startup disk and internal disks are never shown.
- **MBR or GPT, UEFI or legacy BIOS.** Sensible defaults for Windows drives, and the choice when a computer needs something else.
- **Windows 11 options.** Skip the TPM, Secure Boot and RAM checks, or the Microsoft account requirement.
- **Large Windows images.** Splits an `install.wim` or `install.esd` over 4 GB by itself, converting it first when needed; nothing else to install.
- **Clear progress.** Write speed, time left, a log, SHA-256 checksums, and a warning when the USB connection is slow.
- **Feels at home.** English and Turkish, light and dark mode.
- **Private.** Goes online only to look for a new version, at most once a day, and you can turn that off.

<br clear="right">

## Tested with

| Image | Automated tests | Real ISO booted in a virtual machine | Real hardware |
| --- | --- | --- | --- |
| Windows 11 26H2 | ✅ | ✅ UEFI and BIOS | ✅ Dell Vostro 3420 |
| Debian 13.8 netinst | ✅ | ✅ UEFI and BIOS | ✅ Dell Vostro 3420 |
| Ubuntu Server 26.04.1 | ✅ | ✅ UEFI and BIOS | ✅ HPE ProLiant ML30 Gen10 |
| Windows Server 2022 | ✅ | ✅ UEFI, up to the edition list; BIOS, up to the first setup screen | ✅ HPE ProLiant ML30 Gen10 |
| VMware ESXi 8.0 U3 (HPE) | ✅ | ✅ UEFI, up to the installer | ✅ HPE ProLiant DL380 Gen10 |
| VMware ESXi 8.0 U3 (Dell) | ✅ | ✅ UEFI, up to the installer | ✅ Dell PowerEdge R740 |

ESXi drives boot with UEFI only. Windows and Windows Server drives boot with UEFI, and with legacy BIOS when you choose it; legacy BIOS has not been tried on a real computer yet.

<details>
<summary>Test details</summary>

- Dell Vostro 3420: Windows 11 was installed from an MBR and from a GPT drive and starts without the USB drive. Intel VMD was on, so the Intel RST driver had to be loaded in Windows Setup.
- Legacy BIOS: the drives started Windows Setup in a virtual machine; no installation was completed that way.
- The Windows Server test on real hardware was done with an earlier version.
- TPM / Secure Boot option: on a virtual machine without either, Windows 11 26H2 Setup stopped with the option off and went on to the licence screen with it on. The RAM check was not tested separately.
- Microsoft account option: Windows 11 Home 26H2 was installed from start to finish on a virtual machine without internet and reached the desktop with a local account.

</details>

Tried Sufur on another computer or with another image? [Tell us how it went](https://github.com/askimcanyapagan/sufur/issues).

## Installing

With [Homebrew](https://brew.sh):

```bash
brew install --cask askimcanyapagan/sufur/sufur
```

Or by hand:

1. Download the `.dmg` file from the [Releases page](https://github.com/askimcanyapagan/sufur/releases), open it and drag Sufur to Applications.
2. Open Sufur. macOS says it cannot verify the app, because Sufur is not signed with a paid Apple developer certificate. Close that message.
3. Open System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Sufur. This is needed only once.

macOS may ask for the same permission after a Homebrew install. Works on macOS 13 or later, Apple silicon and Intel.

## Building

Requires macOS 13 or later and the Xcode Command Line Tools.

```bash
swift test
scripts/build-app.sh
open build/Sufur.app
```

## Windows licences and trademarks

Sufur does not include or download Windows or any other operating system; you choose an image you already have. The options that skip the TPM, Secure Boot, RAM and Microsoft account checks only change Setup. They do not activate Windows and do not replace a licence. Microsoft may not support or update a computer that does not meet the Windows 11 requirements.

Sufur is inspired by Rufus, but it is not affiliated with the Rufus project and contains none of its code. Windows, macOS, VMware ESXi, Rufus and other names belong to their owners. Sufur is not affiliated with or endorsed by them.

Looking for a Linux tool? [AnuthaDev/sufur](https://github.com/AnuthaDev/sufur) is a separate project with the same name; the two are not related.

## Support the project

Sufur is free. If you would like to say thanks, see [Support the Project](DONATE.md). ❤️

## License

GPL-3.0, see [LICENSE](LICENSE). The app includes the [wimlib](https://wimlib.net) tool by Eric Biggers (GPL-3.0-or-later); `scripts/build-wimlib.sh` builds it from the official source code.
