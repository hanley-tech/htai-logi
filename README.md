![HT Logi with interactive G502 X mouse and Yeti GX microphone models](docs/images/hero.png)

# HT Logi — Logitech G502 X and Yeti GX controls for macOS

HT Logi is a native **Logitech G HUB alternative for macOS 26 and later** for two USB devices. Set DPI and test all 11 switches on the wired **Logitech G502 X** mouse. Adjust gain, mute and sample rate on the **Logitech G Yeti GX** microphone.

**[Download HT Logi 0.6.0 beta for Mac](https://github.com/hanley-tech/htai-logi/releases/download/v0.6.0/HT-Logi-0.6.0-universal.dmg)**

[Install on your Mac](#install-on-your-mac) · [Build from source](#build-on-your-mac) · [Check device support](#supported-logitech-devices) · [Troubleshooting](#troubleshooting) · [Request a feature](https://github.com/hanley-tech/htai-logi/issues/new?template=03-feature.yml)

## Supported Logitech devices

| Device | Connection | Controls and tests |
| --- | --- | --- |
| **G502 X** | Wired USB · `046d:c099` | DPI, presets, factory profiles, wheel settings, button and motion tests |
| **Yeti GX** | USB · `046d:0afc` | Hardware gain, mute, Smart Audio Lock, Mac input level, sample rate, RGB and audio tests |

| Mouse live mirror | Microphone input |
| --- | --- |
| [![G502 X side view with the live switch counters paused](docs/images/live-mirror.png)](docs/images/live-mirror.png) | [![Yeti GX gain, lock and audio settings](docs/images/mic-input.png)](docs/images/mic-input.png) |

### How do I change G502 X DPI on a Mac?

Choose **G502 X → Tune**, enter a value from 100 to 25,600 in steps of 50 and click **Apply**. Click the star to save a preset on this Mac. Switching profiles or reconnecting the mouse can replace the active DPI.

**Buttons** shows the factory assignments. Button remapping and polling rate changes are unavailable. The wired G502 X has no adjustable RGB. The LIGHTSPEED and PLUS variants still need separate testing.

### How do I test mouse buttons and scrolling?

Turn on **Live highlights** under the 3D mouse to open **Test → Live mirror**. Keep the pointer over the model and press, hold, tilt or scroll. The model highlights each input and counts presses. Normal mouse actions still happen.

Turn the switch off to drag the model, then turn it back on to test from that angle. **Test → Measurements** estimates the motion report rate and checks sensitivity over a 10 cm pass.

### How do I adjust Yeti GX gain and sample rate?

Choose **Yeti GX → Input**. Microphone gain controls the hardware, while Mac input level controls the signal in macOS. Our USB test unit reported **48 kHz and 96 kHz**. Stop apps using the mic before changing the sample rate and confirm the change in HT Logi.

**Test** shows input level and clipping and lets you record and play back up to ten seconds. **Lights** previews Solid, Breathe, Cycle and Wave. Click **Apply effect** to send the selected effect. The wheel's narrow status LED is separate from the RGB ring.

The test microphone advertised all four effects. The ring is a simulation because the mic does not report its current colors. Physical lighting changes and live recording still need tester confirmation.

### Do I need Logitech G HUB or a driver?

HT Logi uses macOS IOKit and HID++ to communicate with the wired G502 X directly. It uses Core Audio and HID++ for the Yeti GX. The Mac used for Yeti GX testing already had Logitech’s audio driver installed. Operation without that driver is unverified.

Keep G HUB for firmware updates and Blue VO!CE effects. If settings change unexpectedly, quit G HUB and retry. See the [device protocols and test notes](docs/techdesign.md) for implementation details.

## Help add your device

**Our goal is to support every Logitech device ever made.** We add models and connection types as we find people who can test them. [Volunteer to test your device](https://github.com/hanley-tech/htai-logi/issues/new?template=01-volunteer.yml), including older or discontinued hardware. No coding experience is required.

1. Search [Issues](https://github.com/hanley-tech/htai-logi/issues) for the exact model and connection. If you find a match, comment there with your setup.
2. Otherwise, choose **Issues → New issue → Volunteer to test a device**. Include your model, connection, macOS version and the first control you'd like to try.
3. Follow the thread. We'll start with detection, then check individual controls with someone who owns that hardware.

A Bluetooth connection and a USB receiver can behave differently, even on the same device. A listing in the device inventory only confirms that macOS sees an interface. We add support to the table above after testing. There's no guaranteed release date for a particular model.

## Install on your Mac

The Developer ID signed and Apple-notarized universal DMG targets **macOS 26 or later** on Apple silicon and Intel. You can install it without Xcode or Terminal.

1. Download the [0.6.0 beta DMG](https://github.com/hanley-tech/htai-logi/releases/download/v0.6.0/HT-Logi-0.6.0-universal.dmg) or check [GitHub Releases](https://github.com/hanley-tech/htai-logi/releases) for newer versions. The source archives are for developers.
2. Open the DMG, drag **HT Logi** into **Applications**, then eject the disk image.
3. Open **HT Logi** from Applications and select your device. For the mouse, grant [Input Monitoring](#why-does-the-g502-x-show-unavailable) and reopen the app. Microphone access is requested when you start an audio test.

The app includes the original 3D models. The optional [detailed models](#choose-a-3d-model) require a separate download.

## Build on your Mac

Use macOS 26 or later with Xcode and the macOS 26 SDK or newer. Run these commands from the project folder.

```sh
./build.sh
open "build/HT Logi.app"
```

The build runs checks, compiles the app and command-line tool, and signs the app locally. For a local install, quit the app and run `./build.sh --install` to copy it to `~/Applications` and launch it.

Set `SIGN_ID` to the existing signing identity when updating a signed installation.

### Choose a 3D model

**Abstract** is the default. These models are drawn from Swift code and work offline.

For **Logitech Detailed**, review [Logitech’s terms of use](https://www.logitech.com/en-us/tos/terms) before downloading. Run `./fetch-models.sh` from the project folder. The script retrieves four models directly from Logitech, verifies their SHA-256 checksums and installs them in `~/Library/Application Support/HT Logi/Models`. Select **Logitech Detailed** in the app. No rebuild is needed.

The vendor models stay outside the repository. Downloading them through this script grants no redistribution rights.

## Troubleshooting

### Why does the G502 X show Unavailable?

Connect one wired G502 X directly over USB. In **System Settings → Privacy & Security → Input Monitoring**, enable HT Logi, quit it with Command-Q and reopen it. macOS restricts the interface that carries the mouse’s settings. After a signing change you may need to remove the old entry and add the new app.

### Why aren't mouse clicks lighting up the model?

Bring HT Logi to the front and turn on **Live highlights**. Look for **Live inputs** under **Test → Live mirror**. The app stops listening when you switch away. If you see a connection error, reconnect the mouse and select **Retry**.

If the problem persists, [report a bug](https://github.com/hanley-tech/htai-logi/issues/new?template=02-bug.yml) with your exact model, connection and macOS version.

## Privacy

- **Input Monitoring** allows HT Logi to read mouse settings and test inputs. The app does not record keystrokes or upload mouse activity.
- **Microphone** access is requested when you start the meter or record a test. Clips stay in memory until you clear them or leave the test view.
- **Issue reports** are public. Omit serial numbers, Bluetooth addresses, contact details and audio recordings.

## Command line

Run `./build.sh --check` to compile the code and run hardware-independent checks without installing the app. Then use any of these commands from the project folder.

| Command | Action |
| --- | --- |
| `build/htlogi devices` | List local Logitech HID product IDs and connection types without serial numbers or custom device names |
| `build/htlogi` | Read the wired G502 X settings |
| `build/htlogi 1600` | Set the wired G502 X to 1600 DPI and verify it |

A receiver may show only its own product ID. You can volunteer even if the list is empty.

See the [contribution guide](CONTRIBUTING.md) and [technical design](docs/techdesign.md) for more detail.

HT Logi is an independent project. Logitech does not sponsor or endorse it. Product names and trademarks belong to their respective owners.
