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
2. Connect a 40 Gbps Thunderbolt 3 or 4 cable directly between the Macs. Enable Thunderbolt Bridge in Network settings on both. This version expects IPv6 link-local addressing on `bridge0`. It does not use Wi-Fi. Use only a trusted direct link. The stream has no authentication or encryption.
3. Open `monitorOS.app` on the source Mac. Allow Local Network and Screen Recording when prompted. If macOS requests a restart of the app, quit from the two-display menu bar icon and reopen it. Allow incoming connections on the iMac if prompted.
4. In Displays on the source Mac, arrange the virtual display as an extended desktop. Drag a window across. The iMac enters full screen on the first frame. Its own keyboard and mouse still control the iMac.
5. Press ⌘I on the iMac to check the Metal output. For 5120 × 2880 use the default Retina setting on the iMac (2560 × 1440 logical points at 2×). Control-Command-F toggles full screen. Command-Q closes the receiver. Quit the sender from its menu bar icon to release the virtual display.

## Verification and troubleshooting

- Run `swift test --package-path apps/receiver-macos` and `swift test --package-path apps/helper-macos` on the build Mac. The receiver tests use a socket pair and a Metal render target. They do not measure physical panel refresh or Thunderbolt throughput.
- If discovery stalls, check `ifconfig bridge0` on both machines for an active link with an `inet6 fe80` address. On the source Mac, `dns-sd -B _monitoros._tcp local.` should show the receiver. Press Control-C to stop browsing.
- Check `~/Library/Logs/monitorOS/helper.log` and `controller.log` in the same directory on the source Mac. Reconnect the cable and verify that the next session redraws the entire desktop.
- The sender uses private virtual display APIs. OS updates can affect compatibility. The video carries full-resolution luma and horizontally subsampled chroma (4:2:2). Fine colored edges may soften. Audio, remote brightness, keyboard and mouse forwarding are outside this build.

## Follow-up work

- [ ] **Clamshell mode.** Test whether the MacBook keeps the virtual display active with the lid closed and external power connected. Check lid reopen, sleep and wake, and cable reconnection. Verify that the 5K desktop remains usable and windows stay accessible.
- [ ] **Mouse and keyboard passthrough.** Let the iMac's mouse and keyboard control the source Mac during a session. Require explicit pairing and authenticated, encrypted input. Test pointer mapping, scrolling, dragging, modifiers and shortcuts. Provide a local escape shortcut and release held keys and buttons on disconnect or focus loss.
