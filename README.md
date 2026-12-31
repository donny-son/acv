<p align="center">
  <img src="apps/receiver-macos/Branding/ACV.png" width="96" alt="ACV">
</p>
<h1 align="center">ACV · Apple Cider Vinegar</h1>
<p align="center"><strong>Better with age.</strong></p>

Turn a 27-inch Retina 5K iMac into a second display over Thunderbolt. Both computers keep running macOS. The iMac can also share its keyboard, mouse and speakers with the other Mac.

**ACV is an independent fork of [monitorOS](https://github.com/eriskhan/monitorOS), created by [Eriskhan Geshaev](https://geshaev.eu).** His virtual display, capture and transport code makes this project possible. ACV adds a native macOS receiver for Intel iMacs, paired input, full-color video, audio mirroring and signed updates.

![Connect the Apple Silicon Mac running ACV directly to the Intel 5K iMac running ACV Receiver with a 40 Gb/s Thunderbolt 3 or 4 cable.](docs/images/connect.svg)

## 1. Install one app on each Mac

Both Macs need **macOS 13 or later**. We tested the receiver on a 2020 27-inch Retina 5K iMac (`iMac20,1`).

| Computer | Download | Move to Applications |
| --- | --- | --- |
| Apple Silicon Mac whose desktop you want to extend | [Download sender ZIP](https://github.com/donny-son/imac-27-monitor/releases/latest/download/ACV-Sender-AppleSilicon.zip) | **ACV.app** |
| Intel iMac you want to use as a display | [Download receiver ZIP](https://github.com/donny-son/imac-27-monitor/releases/latest/download/ACV-Receiver-Intel.zip) | **ACV Receiver.app** |

Open this page on each Mac, download the matching ZIP and double-click it to unzip. Drag the app into **Applications**.

Already using monitorOS 0.2.0 or ACV? Choose **Check for Updates…** on both Macs instead. Look in the sender’s menu bar icon and the receiver’s application menu.

## 2. Connect and start the display

Use a **40 Gb/s Thunderbolt 3 or 4 cable** directly between the two Macs. A USB-C charging cable can look identical. Check the cable’s Thunderbolt rating.

> **Use a trusted direct connection.** Video and mirrored audio travel unencrypted. Paired keyboard and mouse input is encrypted.

1. **On both Macs**, open **System Settings → Network** and make sure **Thunderbolt Bridge** is active. Allow Local Network access if prompted when you open the apps.
2. **On the iMac**, open **ACV Receiver** and allow incoming connections if asked. “Waiting for ACV on Thunderbolt Bridge” is normal until the sender connects.
3. **On the sending Mac**, open **ACV**. Look for the two-display icon in the menu bar. Grant **Screen Recording** access in **System Settings → Privacy & Security**. If prompted, quit ACV from its menu bar icon and reopen it.

The iMac switches to full screen automatically when the first frame arrives. An empty desktop is normal. Move a window onto it next.

## 3. Move a window to the iMac

![With the iMac on the right, place its display rectangle to the right of the MacBook in Displays, then drag a window past the MacBook’s right edge.](docs/images/arrange.svg)

On the **sending Mac**, open **System Settings → Displays**. Set the new display to **Extended display**, then choose **Arrange**. Drag the rectangles to match the positions of your screens. Drag a window by its title bar through the shared edge.

**Check for 5K.** Press **⌘I** in ACV Receiver on the iMac. Look for **5120 × 2880** output. If it differs, use the iMac’s default Retina setting (2560 × 1440 at 2×) and enter full screen with **Control–Command–F**.

You can stop here if you only want a second display.

## 4. Use the iMac keyboard and mouse (optional)

1. **On the iMac**, click inside ACV Receiver and press **⌘K** to request control.
2. **On the sending Mac**, compare all three groups of characters with the iMac. Choose **Allow Control** only if you started the request and every group matches. Otherwise choose **Deny**.
3. **On the iMac**, press **⌘K** again to start. If either Mac asks for **Accessibility** access, grant it to the corresponding app in **System Settings → Privacy & Security → Accessibility**, then retry **⌘K**.

![Illustration of matching three-part codes on the iMac and sending Mac. Your code will be different.](docs/images/pair.svg)

**Press Control–Option–Esc on the iMac to return control to the iMac.** Press **⌘K** in ACV Receiver to resume.

## If you get stuck

| What you see | What to try |
| --- | --- |
| Waiting for ACV on Thunderbolt Bridge | Check the cable rating, Thunderbolt Bridge on both Macs and the sender’s menu bar icon. ACV cannot discover the iMac over Wi-Fi. |
| Connected but waiting for the first frame | Check Screen Recording access on the sender, then quit and reopen ACV. |
| The desktop freezes when you close the MacBook | Reopen the lid, connect power and check **Clamshell & Input…** in the sender menu. [Closed-display setup](apps/receiver-macos/README.md#closed-display-mode) |
| Shortcuts still run on the iMac | Check Accessibility on both Macs, focus ACV Receiver and press **⌘K** to resume control. Some system shortcuts stay local. |

ACV follows the language selected on each Mac. Supported languages include English, 한국어, 日本語, 简体中文, Français, Deutsch and Español.

[Setup, updates and troubleshooting](apps/receiver-macos/README.md) · [Releases](https://github.com/donny-son/imac-27-monitor/releases) · [Original monitorOS Linux appliance guide](MONITOROS.md)

## Why the name?

Apple cider vinegar gives apples a second use. ACV does the same for a Mac whose display still has years left in it.

## Attribution and license

Original monitorOS code **© 2026 Eriskhan Geshaev**. The original [MIT License](LICENSE) is preserved in this repository and in both app bundles. See [third-party notices](THIRD_PARTY_NOTICES.md) for the other contributors and their licenses. ACV is maintained independently and is not an Apple product.
