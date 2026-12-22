# HT Logi

Run `./build.sh` to compile the native app and CLI and test all valid sensitivity encodings without a mouse. Run `build/check --read` for a read-only integration test with one wired 046d:c099 attached. Read docs/techdesign.md before changing the protocol. Use `htlogi` with no arguments to inspect the device. Passing a number changes live DPI. Keep tests read-only on the user's mouse unless a live adjustment is intended.

Run `./preview.sh` to build a temporary native preview and capture Tune, Buttons, Test and Device with live read-only data in build/mouse-tab-{0,1,2,3}.png. It needs an unlocked desktop and Screen Recording access for the invoking terminal. It never starts a motion test. `./build.sh` also verifies simulated motion, scroll and binding decoding.

Use `./build.sh --check` for hardware-independent protocol and CLI tests plus compilation. Run `build/htlogi devices` for a privacy-filtered HID inventory. Keep signing names and personal configuration out of source control.

The default style uses original procedural shapes. `./model-preview.sh` checks the mouse and microphone and saves transparent renders to build/abstract-*.png. To test the optional Detailed style, run `./fetch-models.sh` once after reviewing the terms in README, then `./model-preview.sh --detailed`. Verify the local files offline with `./fetch-models.sh --verify`. Keep vendor models and detailed renders out of public distributions. Use the same signing identity on upgrades to preserve Input Monitoring authorization.

For live mirror changes, build/check exercises all 11 button masks, chords, quick releases and scroll reversals. Launch the installed app with --test to exercise the live HID++ subscription. Switch away to stop. Keep the preview's Test tab inactive during capture to avoid streaming.

The full build runs ModelCheck.swift against both abstract finishes. It casts rays at G4, G5, the paddle and the stationary side panel. Check the procedural controls or the detailed face ranges in MouseModel.swift if this fails. Tools/Icon.swift draws the standalone icon.

For Yeti GX use `./preview.sh yeti mouse` for both sets of native previews (build/yeti-tab-*.png and build/mouse-tab-*.png). Run `build/yeti-check --read` after ./build.sh to verify both Core Audio and HID++ settings, firmware and supported RGB effects without audio capture or configuration changes. The normal build tests synthetic levels, clipping, recording limits, hardware field validation and effect packet encoding. No microphone permission needed for these checks.

`build/yeti-check --read --poll 100` exercises sustained read-only HID++ sampling, recording the longest three-field read. The normal build simulates missed read and write replies and verifies automatic resumption without write replay.

## GitHub repository settings

Use this About description when publishing and update it when supported models change.

> Native Logitech G HUB alternative for macOS. Set G502 X wired mouse DPI, test clicks and scrolling, and adjust Yeti GX microphone gain, sample rate and RGB.

Suggested topics are `logitech`, `logitech-g-hub`, `g502-x`, `yeti-gx`, `macos`, `mouse`, `mouse-dpi`, `microphone`, `hidpp`, `coreaudio`, `swift`, `swiftui` and `scenekit`.

Use `docs/images/social.png` as the social preview. Enable Issues for the three forms on the default branch. Keep the README support table limited to verified devices and identify experimental features explicitly.

## Distributable build

Run `./release.sh` with `SIGN_ID` set to a Developer ID Application identity and `NOTARY_PROFILE` set to a stored notarytool Keychain profile. This requires create-dmg, a GUI session for Finder layout, and an Apple SDK supporting both architectures. The script submits the signed DMG to Apple and checks the stapled ticket, mounted app and Gatekeeper before copying the DMG and SHA-256 file into `build/releases/`. It does not publish to GitHub. See [distribution](docs/techdesign.md#distribution).
