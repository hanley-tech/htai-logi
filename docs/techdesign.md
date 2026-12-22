# HT Logi for macOS

## Getting started

Open ~/Applications/HT Logi.app. In System Settings → Privacy & Security → Input Monitoring, enable HT Logi. If absent, click + and select the app. Quit with Command-Q and reopen. The G502 X presents the HID++ channel on a keyboard interface, so macOS restricts access. The app uses matching HID++ responses only. It has no keystroke recording, network service or login item.

Type a number and press Return, or drag and click Apply DPI. The star stores or removes the displayed value in UserDefaults. Presets in the window and menu bar apply immediately. Restore returns to the sensitivity read at launch. The mouse icon stays in the menu bar after the window closes.

Run `htlogi` to read the mouse and `htlogi 1600` to apply and verify 1600 DPI. Terminal may separately require Input Monitoring. Quit G HUB if settings keep changing. The app never stops other programs.

## Implementation

Run `./build.sh --install` with Swift and the macOS SDK to build, test, sign with SIGN_ID or an ad-hoc signature, install and launch. Set SIGN_ID explicitly to replace a signed installation. Quit the old copy first. A changed signature can require granting permission again. To install the CLI, run `install -m755 build/htlogi ~/.local/bin/htlogi`.

Mouse.swift opens only the 20-byte output interface of a single wired USB 046d:c099 in shared mode. Each operation discovers feature indices via root, matches responses by command and feature on a private worker thread, and checks device readback. The window polls while active and stops on error until refreshed. Feature 0x2201 supplies the sensor range and live DPI. Feature 0x8060 supplies the polling interval. Direct rate writes returned error 2 in onboard mode, so rate is informational.

For 0x8100, the factory selector requires an erased first user directory block, an active factory profile and the two expected ROM entries. Switching selects a profile without writing sectors. No custom button programming or persistent profile editing. DPI buttons, reconnecting, other software and profile changes can override live adjustments.

## References

- [Logitech G502 X guide](https://www.logitech.com/assets/66193/2/g502-x-artanis-web-qsg.pdf)
- [HID++ feature and report descriptions](https://github.com/Ahmedxsaad/g502-hub/blob/main/docs/protocol.md)
- [libratbag HID++ implementation](https://github.com/libratbag/libratbag/blob/master/src/hidpp20.c)

## Mouse controls

The main window follows the system glass style. MouseModel.swift builds an illustrative G502 X in SceneKit. Drag it, choose a camera or select an input. Buttons previews both factory ROMs and the Productivity G-Shift layer independently of the live profile. The two additional scroll directions share the wheel mesh. The physical ratchet switch is mechanical. It cannot be driven by software.

Details.swift enumerates feature and firmware versions, validates the format 4 layout and reads factory sectors 0x0101 and 0x0102 without writing flash. Tune can select an existing stage via 0x8100 function 12. Wheel settings use 0x2121 functions 1 and 2, preserving unrelated flags and checking the readback. The hardware inversion combines with macOS Natural Scrolling. High resolution can increase scrolling speed. Reported ratchet state is from function 3.

Lab.swift opens the 13-byte pointer interface during a test, timestamps motion in 250 ms bins, tracks click edges and counts wheel and pan units. Tests stop on app deactivation or leaving the view. The 10 cm pass estimates CPI from net X/Y displacement after a three-second delay. No data is uploaded. Peak motion rate depends on movement and host delivery. It cannot measure click latency. The defaults on this mouse expose five normal clicks to macOS. DPI, G-Shift and profile actions can stay inside the firmware.

For repeat installs use the same local Apple Development identity via SIGN_ID to keep the signing requirement consistent. The first change from ad-hoc signing may require enabling Input Monitoring again. Tools/Icon.swift draws the app icon in AppKit at all standard icon sizes. Run ./preview.sh for window snapshots.

Additional references include [Solaar's wheel flags](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/settings_templates.py), [wired device catalogue](https://github.com/pwr-Solaar/Solaar/issues/3025) and [PeriHub's profile support](https://github.com/hex-dump/perihub/blob/main/docs/devices.md).

## 3D model styles

The default Abstract style builds original shapes in SceneKit. The mouse uses a loft across rounded sections, separate thumb caps and a wheel with a rotating index mark. The microphone uses a capsule, grille, desk stand and separate controls. Neither needs a downloaded asset. The app stores the selected style across devices. Each finish is a separate local preference because the hardware has no verified color mapping.

Logitech Detailed is optional. Only an explicit `./fetch-models.sh` retrieves files. It reads Resources/models.txt and checks the hash and archive before installing into `~/Library/Application Support/HT Logi/Models`. ModelAssets.verified checks the selected file again before SceneKit reads it. Missing or changed assets display an error. Reselect the style after fixing the files. No vendor models go into the bundle, app icon, repository or README artwork.

Detailed mode separates control surfaces by triangle indices for these specific files. If Logitech changes a file, inspect the topology and confirm all control targets before updating the manifest. Both styles use the wheel edges for tilt, with a common control index for scroll. Run `./model-preview.sh --detailed` to check both styles.

## Live mirror

Test opens on Live mirror. It listens only while that view is active. Live highlights under the model opens Test from the other mouse tabs. Turn it off to stop the stream and drag the model, then turn it on to resume at the same angle. Measurements uses a separate timed session and hides the switch. The viewer uses shared input and leaves normal mouse actions enabled. Keep the pointer over the model for button and wheel tests. The model still uses the three camera presets during live testing. Rotation by dragging is disabled while highlights are on so a primary click can be held without disturbing the camera.

Mouse.swift uses HID++ 0x8110 functions 1 and 2 to start and stop physical button notifications. They report a big-endian held mask for 11 switches in the [wired G502 X slot order](https://github.com/AprilNEA/OpenLogi/pull/1350). Command replies use a private run loop mode. The stream switches to common modes for tracking, then back before stop. No changes to onboard profiles or button assignments. LabSession reads wheel deltas and X/Y from the pointer interface. 60 Hz visual updates coalesce input reports. TwinInput preserves quick taps for 120 ms, counts rising edges and keeps held switches lit. The shell stays fixed. A scaled trail next to the X and Y counts shows the last 90 motion samples. Wheel rotation is illustrative, scaled by the reported resolution. Reduce Motion keeps the highlights and counters without the moving parts. The physical ratchet switch is shown via the wheel state readout.

Launch directly via `open "$HOME/Applications/HT Logi.app" --args --test` when the app is closed. The 11-switch test counts physical button actions independently of the wheel's signed scroll units.

In Detailed mode G4 (Back) uses the rear thumb cap on shell faces 5094–5512. G5 (Forward) uses the front cap on faces 4624–5093. The triangular panel between G5 and the paddle belongs to the housing. ModelCheck.swift verifies these surfaces in both finishes using side-view rays in millimeters.

## Yeti GX

Switch between G502 X and Yeti GX in the window or menu bar. The last manual selection and each 3D finish are local preferences. Use --yeti or --test on cold launch to go straight to the microphone or mouse test, respectively.

The Yeti GX has two separate level controls on this Mac. YetiHardware.swift reads HID++ 0x8370 gain (0–100), physical mute and Smart Audio Lock, then verifies writes against the reported fields. YetiAudio.swift binds to Core Audio model UID Yeti GX:046D:0AFC, never an arbitrary default device. It reads Mac input level, mute, rate, default and running status. Sample-rate changes require an idle input and confirmation. Existing LogiGamingAudio.driver was installed during testing. Current reads are verified with this driver present. No additional driver was installed.

YetiLighting.swift serializes HID traffic on the same queue as the hardware settings and discovers 0x8071 effect indices before writing. The user can apply Solid, Breathe, Cycle or Wave, or release control to firmware. An acknowledgment confirms a command reply, not the colors physically emitted. G HUB may compete for control. The Lights tab simulates the draft on a SceneKit sleeve, including brightness and period. Reduce Motion pauses the animation. No live RGB readback is available. A narrow LED on the gain wheel shows red for hardware mute, cyan for lock, green for input use and white for idle. The preview does not simulate the clipping flash. The Smart Audio Lock switch is different from software Blue VO!CE effects. Firmware updates and Blue VO!CE remain in G HUB.

AudioTest.swift requests microphone permission only on Start meter or Record. The queue is bound to the actual Yeti GX input UID and checked before starting. The test requests mono 48 kHz signed 16-bit PCM, independently of the device's nominal rate. Up to ten seconds of audio stay in memory until cleared or leaving the test view. Playback uses the current Mac output. No files or network requests are involved. Launching the app does not start audio capture.

References include the [wheel guide](https://support.logi.com/hc/en-us/articles/16335666077207), [G HUB guide](https://support.logi.com/hc/en-nz/articles/16336299275031), [Yeti GX HID++ field documentation](https://github.com/hicham-bouchikhi/yeti-gx-linux), and [Solaar RGB controls](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/rgb_power.py).

## Yeti reply handling

The Yeti panel holds one YetiConnection while visible and serializes settings and lighting commands. An independent IOHID dispatch queue handles replies. Runtime feature indices live only on that connection. Field reads use the 7-byte report. Each request checks its transaction ID and hardware reads also check the field number. The cancellation handler retains the callback buffer until queued reports finish.

A missing reply now marks the preceding hardware reading as stale, disables changes and keeps the regular sampling schedule active. Only confirmed readings re-enable controls. Writes are never replayed. An unconfirmed write stays flagged after the next sample until the user refreshes or requests another action. A device removal or protocol error remains visible and requires a fresh connection.

## Distribution

`release.sh` builds in an isolated directory under `build/`. It runs the normal tests, compiles a second architecture and merges both slices into one executable. The script checks each slice against `LSMinimumSystemVersion` to catch SDK defaults that would silently raise the minimum system requirement.

Install create-dmg with `brew install create-dmg`. Configure a local Keychain profile using `xcrun notarytool store-credentials`. Set `SIGN_ID` and `NOTARY_PROFILE` in your shell and run `./release.sh`. Use a Developer ID Application identity. The signed app uses the hardened runtime with audio input enabled for user-initiated microphone tests. It keeps the same bundle identifier as development builds. A change of signing identity may require granting Input Monitoring again.

The script signs the disk image, submits it to Apple, staples the accepted ticket, and mounts it read-only to check Gatekeeper, the application signature and the Applications shortcut. The checksum covers the final stapled DMG. Attach both output files from `build/releases/` to the matching GitHub release. Keep the distribution work directory, signing information and Apple logs out of Git.
