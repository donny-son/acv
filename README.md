<p align="center">
  <img src="apps/receiver-macos/Branding/ACV.png" width="144" alt="ACV">
</p>
<h1 align="center">ACV · Apple Cider Vinegar</h1>
<p align="center"><strong>Better with age.</strong></p>

Turn a 27-inch Retina 5K iMac into a second display over Thunderbolt. Both computers keep running macOS. The iMac can also share its keyboard, mouse and speakers with the other Mac.

**ACV is an independent fork of [monitorOS](https://github.com/eriskhan/monitorOS), created by [Eriskhan Geshaev](https://geshaev.eu).** His virtual display, capture and transport code makes this project possible. ACV adds a native macOS receiver for Intel iMacs, paired input, full-color video, audio mirroring and signed updates.

## Get ACV

| Computer | Download |
| --- | --- |
| Apple Silicon Mac | [ACV · Sender](https://github.com/donny-son/imac-27-monitor/releases/latest/download/ACV-Sender-AppleSilicon.zip) |
| Intel Retina 5K iMac | [ACV Receiver](https://github.com/donny-son/imac-27-monitor/releases/latest/download/ACV-Receiver-Intel.zip) |

Use macOS 13 or later and a direct 40 Gb/s Thunderbolt 3 or 4 cable. Tested with the 2020 iMac20,1. Use a trusted connection because desktop video and mirrored audio travel unencrypted. Paired input is encrypted.

1. Unzip each app and put it in Applications on the corresponding Mac. If you already run monitorOS 0.2.0, choose **Check for Updates…** on each Mac instead.
2. Open both apps, enable Thunderbolt Bridge and allow the requested permissions. Arrange the new desktop in Displays on the sender.
3. To control the sender, press **⌘K** on the iMac, compare the codes and approve the connection on the sender. Press **⌘K** again to start. **Control–Option–Esc** releases control.

ACV follows the language selected on each Mac. Supported languages include English, 한국어, 日本語, 简体中文, Français, Deutsch and Español.

[Setup, updates and troubleshooting](apps/receiver-macos/README.md) · [Releases](https://github.com/donny-son/imac-27-monitor/releases) · [Original monitorOS Linux appliance guide](MONITOROS.md)

## Why the name?

Apple cider vinegar gives apples a second use. ACV does the same for a Mac whose display still has years left in it.

## Attribution and license

Original monitorOS code **© 2026 Eriskhan Geshaev**. The original [MIT License](LICENSE) is preserved in this repository and in both app bundles. See [third-party notices](THIRD_PARTY_NOTICES.md) for the other contributors and their licenses. ACV is maintained independently and is not an Apple product.
