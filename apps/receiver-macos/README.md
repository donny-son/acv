# ACV Receiver for Intel iMac

This experimental pair extends a Mac desktop onto a 27-inch 5K iMac running macOS 13 or later. It targets iMac20,1 and keeps macOS on both computers. The Intel receiver uses Metal. The sender uses the existing monitorOS virtual display and ScreenCaptureKit helper.

ACV is an independent fork of [monitorOS](https://github.com/eriskhan/monitorOS) by **Eriskhan Geshaev**. Original code © 2026 Eriskhan Geshaev, distributed under the [MIT License](../../LICENSE).

## Languages

ACV and ACV Receiver follow each Mac’s language preference independently. To override it, choose System Settings → General → Language & Region → Applications, add the app, choose a language and reopen it. The available languages are English, 한국어, 日本語, 简体中文, Français, Deutsch and Español. The MacBook’s input source still determines the keyboard layout.

To contribute translations, edit [Localization/messages.txt](Localization/messages.txt). The first column is the English source key. The other columns follow the header. Preserve format placeholders and shortcuts. The build compiles native language folders, checks the UI strings against the source and verifies credits in each bundle.

## Install and update

On each computer, download its ZIP directly from the [latest stable release](https://github.com/donny-son/imac-27-monitor/releases/latest). Use **ACV-Sender-AppleSilicon.zip** on the Apple Silicon Mac and **ACV-Receiver-Intel.zip** on the Intel iMac. Quit both old apps and put each extracted app in Applications. Launch them there. macOS may ask for permissions again because the preview builds were ad hoc signed.

If you have monitorOS 0.2.0, use **Check for Updates…** on both Macs to upgrade in place. ACV keeps the previous bundle IDs and update feeds. Both apps use [Sparkle](https://sparkle-project.org/) to check GitHub every four hours while running. Downloads happen in the background. Quit and reopen each app to finish a staged update, or choose **Check for Updates…** in the sender status menu and the receiver application menu. Use Control–Option–Esc on the receiver first to release remote input. The apps update independently. If you update one manually, check the other as well.

## Permissions after an update

Choose **Permissions…** from the sender’s two-display menu or from **ACV Receiver** on the iMac. On the iMac, release remote control with **Control–Option–Esc** first. Opening the running sender again from Finder also shows this window.

- **Sending Mac** — Screen Recording is required for video. Accessibility lets the sender accept remote input. Allowing it does not approve a pairing request.
- **iMac** — Accessibility forwards shortcuts. Input Monitoring supports Caps Lock tap and hold. The camera and microphone are optional. After granting access, select the sharing command again to start capture.
- **Both Macs** — On macOS 15 or later the panel shows Local Network. Connected means the two Macs have established a session. When disconnected, check the cable and the app’s Local Network setting. macOS does not expose a general permission query for this setting.

The panel rechecks while open. Choose **Allow** to ask macOS, or use the arrow or **Settings…** to open the matching pane. If a switch is already on, use **Show in Finder** to confirm the copy you are running, then try **Quit & Reopen**. If an old approval still blocks the app, expand **Still blocked after an update?** and select **Reset one permission…**. Confirm only the affected permission. This clears the previous decision for that bundle identifier, including older monitorOS copies. Grant access again and retry ⌘K for input. Do not reset working permissions as a routine update step.

## Build on the source Mac

From the repository root with Xcode selected, run

```sh
apps/receiver-macos/build-pair
```

The script produces a sender for the build Mac and a zipped Intel receiver in `apps/receiver-macos/dist`. Both are locally ad hoc signed. The script installs nothing, requires no audio driver and makes no login item. Use this pair independently of the original monitorOS installer. Quit any existing monitorOS sender first.

For a test update on a Mac that already runs the signed release, keep the same Developer ID team and app identifiers. Ad hoc builds can invalidate existing grants. With the signing and notarization credentials described below configured, run this from the repository root to create a notarized pair without publishing.

```sh
MONITOROS_OUT="$PWD/apps/receiver-macos/dist/permissions" apps/receiver-macos/build-pair --notarize
```

## Publish a stable release

1. Update the three-part version in `Cargo.toml` and the notes in `apps/receiver-macos/RELEASE.md`. Run the tests below, commit and push to main.
2. Use the Apple Silicon release Mac with the original two Sparkle signing keys in Keychain, GitHub CLI access, a Developer ID Application certificate and notarization access. Set `APP_IDENTITY` and either `NOTARY_PROFILE` or `ASC_KEY_FILE` and `ASC_ISSUER_ID`. Keep signing credentials out of Git. Back up the original Sparkle keys securely. Losing either key requires a manual reinstall for that app.
3. Run `apps/receiver-macos/release-pair publish`. It signs the apps and embedded framework, submits to Apple, staples both tickets, signs and verifies the ZIPs and feeds, then publishes the four assets together. Without arguments it builds locally. Use `release-pair verify` to recheck the local files.
4. Keep the latest stable release dedicated to this pair. The two GitHub latest-download XML links must always exist. Each signed feed points to a fixed version tag. Do not edit signed assets after generating them. Ordinary pushes and prereleases do not trigger updates.

## Connect

1. Copy `ACV-Receiver-Intel.zip` to the iMac and unzip it. Open **ACV Receiver** there.
2. Connect a 40 Gbps Thunderbolt 3 or 4 cable directly between the Macs. Enable Thunderbolt Bridge in Network settings on both. This version expects IPv6 link-local addressing on `bridge0`. It does not use Wi-Fi. Use only a trusted direct link. Video and mirrored audio have no authentication or encryption. Input uses a separate encrypted channel on the same connection.
3. Open `ACV.app` on the source Mac. Allow Local Network and Screen Recording when prompted. If macOS requests a restart of the app, quit from the two-display menu bar icon and reopen it. Allow incoming connections on the iMac if prompted.
4. In Displays on the source Mac, arrange the virtual display as an extended desktop. Drag a window across. The iMac enters full screen on the first frame. The iMac keyboard and mouse stay local until you enable control.
5. With control released, press ⌘I on the iMac to check the Metal output. For 5120 × 2880 use the default Retina setting on the iMac (2560 × 1440 logical points at 2×). Control-Command-F toggles full screen. Command-Q closes the receiver. Quit the sender from its menu bar icon to release the virtual display.

## Keyboard and mouse

1. Use the updated apps on both computers. In the receiver, press **⌘K** on the iMac keyboard. The receiver shows a code above the video.
2. Compare all three groups with the MacBook approval panel. If they match and you started the request, click **Allow Control** with the MacBook trackpad. If prompted, grant Accessibility access to the sender on the MacBook. If permission was pending, repeat pairing after approval. Deny any unexpected request.
3. Press **⌘K** on the iMac again to start. Allow **ACV Receiver** in Privacy & Security → Accessibility on the iMac, then press **⌘K** again. The receiver intercepts keyboard shortcuts including **⌘Space** before local app dispatch while its window has focus. Try typing in an empty document, dragging a window, scrolling, and using a shortcut. Focus stays with the active app on the MacBook until you click another window.
4. **Control–Option–Esc** on the iMac releases control. Switching away from the receiver also pauses it. Press **⌘K** to resume. Quit the sender to end the session.

The receiver handles events only while its window is active. Some macOS shortcuts, gestures and media keys stay local. Keyboard events use hardware key codes and the MacBook keyboard layout. The virtual display is the pointer target. A heartbeat timeout releases held keys and buttons. Pairing uses a comparison code and authenticated input encryption. Each session uses fresh key material. Anything visible on the desktop can still appear in the unencrypted video.

## Session settings

- **Remember this iMac on both computers** is optional in the MacBook approval panel. Each Mac stores its own identity and the other Mac’s public key in its local Keychain. After automatic re-pairing, press **⌘K** to take control. To reset, use **Forget Paired Mac** on the iMac and **Forget Paired iMac** on the sender. If the identity changes, verify which computer is connected before pairing again.
- **Open at Login** is available on each Mac. Place the apps in Applications and enable it on both to have the apps wait for a Thunderbolt connection after login. macOS may request login item approval.
- **Full RGB · 4:4:4** in the sender menu preserves individual pixel colors for text and graphics. It doubles video payload size for the same updated area. Disable it if scrolling or video slows down.
- **Mirror System Audio to iMac** sends 48 kHz stereo sound to the receiver’s current output device. Select the built-in speakers on the iMac. Sound also plays on the source Mac. Audio starts off when the sender launches. It stays enabled across cable reconnects until switched off or the sender quits. Use only with a trusted direct connection.
- Changing video or audio settings briefly reconnects the stream. Release control first. On the iMac, press **⌘P** for **Live Performance**. This shows received and presented updates per second, media throughput and time from receiving the video header to Metal presentation. It excludes capture and sender processing. A static desktop may show zero updates.

## Closed-display mode

Plug the MacBook into power, establish the stream and pair input with the lid open. Check **Clamshell & Input…** in the sender menu. Close the lid and try typing and moving a window from the iMac. Reopen the lid to verify that both displays recover.

macOS controls lid sleep. While the lid is closed on AC power, the sender requests an idle sleep assertion for the connected session. It releases the assertion when you open the lid, unplug power or disconnect. It does not modify global power settings. If macOS sleeps, reopen the lid, unlock the MacBook and pair again when the stream returns.

## Verification and troubleshooting

- Run `swift test --package-path apps/input-link`, `swift test --package-path apps/receiver-macos` and `swift test --package-path apps/helper-macos` on the build Mac. The receiver tests use a socket pair and a Metal render target. They do not measure physical panel refresh or Thunderbolt throughput.
- If discovery stalls, check `ifconfig bridge0` on both machines for an active link with an `inet6 fe80` address. On the source Mac, `dns-sd -B _monitoros._tcp local.` should show the receiver. Press Control-C to stop browsing.
- Check `~/Library/Logs/monitorOS/helper.log` and `controller.log` in the same directory on the source Mac. Reconnect the cable and verify that the next session redraws the entire desktop.
- The sender uses private virtual display APIs. OS updates can affect compatibility. Default video carries full-resolution luma and horizontally subsampled chroma (4:2:2). Fine colored edges may soften. Remote brightness is outside this build.

## Development builds

See [Testing iMac peripherals](PERIPHERALS.md) for the experimental keyboard mappings, speaker routing, native camera extension and microphone driver.
