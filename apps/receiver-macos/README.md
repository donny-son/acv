# monitorOS Receiver for Intel iMac

This experimental pair extends a Mac desktop onto a 27-inch 5K iMac running macOS 13 or later. It targets iMac20,1 and keeps macOS on both computers. The Intel receiver uses Metal. The sender uses the existing monitorOS virtual display and ScreenCaptureKit helper.

## Build on the source Mac

From the repository root with Xcode selected, run

```sh
apps/receiver-macos/build-pair
```

The script produces a sender for the build Mac and a zipped Intel receiver in `apps/receiver-macos/dist`. Both are locally ad hoc signed. The script installs nothing, requires no audio driver and makes no login item. Use this pair independently of the original monitorOS installer. Quit any existing monitorOS sender first.

## Connect

1. Copy `monitorOS-Receiver-Intel.zip` to the iMac and unzip it. Open **monitorOS Receiver** there.
2. Connect a 40 Gbps Thunderbolt 3 or 4 cable directly between the Macs. Enable Thunderbolt Bridge in Network settings on both. This version expects IPv6 link-local addressing on `bridge0`. It does not use Wi-Fi. Use only a trusted direct link. Video has no authentication or encryption. Input uses a separate encrypted channel on the same connection.
3. Open `monitorOS.app` on the source Mac. Allow Local Network and Screen Recording when prompted. If macOS requests a restart of the app, quit from the two-display menu bar icon and reopen it. Allow incoming connections on the iMac if prompted.
4. In Displays on the source Mac, arrange the virtual display as an extended desktop. Drag a window across. The iMac enters full screen on the first frame. The iMac keyboard and mouse stay local until you enable control.
5. Press ⌘I on the iMac to check the Metal output. For 5120 × 2880 use the default Retina setting on the iMac (2560 × 1440 logical points at 2×). Control-Command-F toggles full screen. Command-Q closes the receiver. Quit the sender from its menu bar icon to release the virtual display.

## Keyboard and mouse

1. Use the updated apps on both computers. In the receiver, press **⌘K** on the iMac keyboard. The receiver shows a code above the video.
2. Compare all three groups with the MacBook approval panel. If they match and you started the request, click **Allow Control** with the MacBook trackpad. If prompted, grant Accessibility access to the sender on the MacBook. If permission was pending, repeat pairing after approval. Deny any unexpected request.
3. Press **⌘K** on the iMac again to start. Try typing in an empty document, dragging a window, scrolling, and using a shortcut. Focus stays with the active app on the MacBook until you click another window.
4. **Control–Option–Esc** on the iMac releases control. Switching away from the receiver also pauses it. Press **⌘K** to resume. Quit the sender to revoke the session. Pair again after reconnecting.

The receiver handles events only while its window is active. Some macOS shortcuts, gestures and media keys stay local. Keyboard events use hardware key codes and the MacBook keyboard layout. The virtual display is the pointer target. A heartbeat timeout releases held keys and buttons. Pairing uses ephemeral CryptoKit keys, a human-verified comparison code and authenticated encryption for input. No pairing credential is saved. Anything visible on the desktop can still appear in the unencrypted video.

## Closed-display mode

Plug the MacBook into power, establish the stream and pair input with the lid open. Check **Clamshell & Input…** in the sender menu. Close the lid and try typing and moving a window from the iMac. Reopen the lid to verify that both displays recover.

macOS controls lid sleep. While the lid is closed on AC power, the sender requests an idle sleep assertion for the connected session. It releases the assertion when you open the lid, unplug power or disconnect. It does not modify global power settings. If macOS sleeps, reopen the lid, unlock the MacBook and pair again when the stream returns.

## Verification and troubleshooting

- Run `swift test --package-path apps/input-link`, `swift test --package-path apps/receiver-macos` and `swift test --package-path apps/helper-macos` on the build Mac. The receiver tests use a socket pair and a Metal render target. They do not measure physical panel refresh or Thunderbolt throughput.
- If discovery stalls, check `ifconfig bridge0` on both machines for an active link with an `inet6 fe80` address. On the source Mac, `dns-sd -B _monitoros._tcp local.` should show the receiver. Press Control-C to stop browsing.
- Check `~/Library/Logs/monitorOS/helper.log` and `controller.log` in the same directory on the source Mac. Reconnect the cable and verify that the next session redraws the entire desktop.
- The sender uses private virtual display APIs. OS updates can affect compatibility. The video carries full-resolution luma and horizontally subsampled chroma (4:2:2). Fine colored edges may soften. Audio and remote brightness are outside this build.
