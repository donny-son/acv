# Testing iMac peripherals

These features are development work after 0.3.0. Build and install both apps for testing. The camera extension and microphone plug-in are separate native Mac components. The local build does not install either one.

## Keyboard

**Use Supported Karabiner Rules** on the sender reads the selected profile in `~/.config/karabiner/karabiner.json` at connection time. Reconnect after editing the profile. ACV translates matching events itself and does not change Karabiner’s configuration. The helper log shows the number of loaded rules.

- The importer handles a subset of basic, single-key complex modifications with explicit left/right modifiers. It supports a modifier hold with a single tap key and a one-second tap timeout. Test Caps Lock alone, then hold Caps Lock while pressing H, J, K and L with a configured Hyper rule.
- The receiver observes the physical Caps Lock usage only during control when requested by this mode or the virtual keyboard. Enable Input Monitoring for ACV Receiver on the iMac if needed and reopen it. Verify both the iMac and sender Caps Lock states afterward.
- Commands, conditions, vendor actions, pointing buttons, simultaneous keys, simple modifications and physical device profiles are outside this importer. **Swap Left Command and Option** is a separate setting for the remote keyboard. Control–Option–Esc is checked on the iMac before remapping.
- There is also a developer-only CoreHID path on macOS 15 or later. With both mapping options off, the sender preference `experimentalVirtualKeyboard` requests a virtual keyboard. It requires a helper authorized for virtual HID. The ordinary build has no such entitlement. Device creation failure leaves CGEvent forwarding enabled. Verify device discovery and rules in Karabiner before relying on this path.

## Audio and camera

1. For speakers, turn on **Mirror System Audio to iMac** on the sender. In ACV Receiver, **Prefer Built-In Speakers** tries the iMac’s internal speakers and falls back to its current output. The sender also plays the sound. This does not create a separate output device in the sending Mac’s Sound settings.
2. For camera and microphone, first provision the native components on the sending Mac as described below. Reconnect and pair with **⌘K**. An older sender does not advertise these capabilities.
3. Release keyboard control with **Control–Option–Esc** to access the iMac menus. Choose **Share iMac Camera** or **Share iMac Microphone** in ACV Receiver and grant permission on the iMac. If the permission prompt interrupts sharing, select the command again. The camera uses the built-in camera at 720p. The microphone uses the current default audio input at 48 kHz. Select the internal microphone in the iMac’s Sound settings first.
4. With the receiver in front, check the red sharing indicator. On the sending Mac, test **ACV iMac Camera** and **ACV iMac Microphone** in a recording app, then in the target call app. Use headphones to avoid feedback during microphone tests.
5. Uncheck each item on the iMac to stop. Keyboard release alone leaves media sharing active. Switching away from the receiver, sleep, session resignation, unpairing or disconnect stops capture. Reconnecting never enables capture automatically.

Camera and microphone data travel in authenticated encrypted records over the paired return path. They are available to host applications with device access while sharing. The existing desktop and speaker stream is unencrypted. Use a trusted direct link. No echo cancellation or lip-sync correction is included. Verify device visibility, latency, permission handling and stop behavior on real hardware before distributing these builds.

## Native component builds

Run these from the repository root on Apple Silicon. Use separate output directories for the standard and extension builds.

```sh
make -C apps/audio-driver-macos test-microphone
apps/audio-driver-macos/build-microphone
ACV_CAMERA=1 MONITOROS_OUT="$PWD/apps/receiver-macos/dist/peripherals" apps/receiver-macos/build-pair
```

- The microphone build creates `apps/audio-driver-macos/build/ACVMicrophone.driver`, a Core Audio HAL plug-in derived from the original monitorOS speaker driver. Its in-process test uses synthetic PCM. Installation requires administrator access to `/Library/Audio/Plug-Ins/HAL` and a reboot or Core Audio restart. The driver accepts PCM through a custom write property. Both the driver and camera extension check the producing process against the signed helper identifier and Apple team. They reject missing client IDs and ad hoc producers. Verify client identification and sustained audio performance under the system sandboxes before release.
- The camera build embeds a Core Media I/O system extension. Ad hoc signing is useful for compilation checks only. For activation, set `APP_IDENTITY`, `ACV_TEAM_ID`, `ACV_SENDER_PROFILE` and `ACV_CAMERA_PROFILE` to the signing identity, team ID and paths to the appropriate Developer ID profiles. The sender ID is `com.monitorOS.controller` with system extension installation enabled. The sandboxed extension ID is `com.monitorOS.controller.camera` with the team-prefixed camera group. Keep profiles out of source control. Install the signed and notarized sender in Applications, select **Install iMac Camera…** and approve the extension in System Settings.
- Standard builds exclude the extension. The microphone driver is outside the Sparkle archives. No automatic driver installation or removal is performed.

## Local verification

The sender helper’s `--self-test` exercises 720p JPEG conversion to a Core Media sample using a synthetic image. It does not start a camera. The separate `--probe-microphone` diagnostic requires an installed microphone driver and a signed helper built with this diagnostic. Run it outside a call, as it writes silence and clears pending virtual microphone data.

```sh
"/Applications/ACV.app/Contents/Helpers/monitoros-helper" --probe-microphone
```

A successful probe reports 50 writes and their mean duration, then exits successfully after clearing the input. It checks the local producer path only. To test the whole connection, share on the iMac, select **ACV iMac Microphone** on the sender, check the input meter and confirm that it drops to silence when sharing stops.
