# Help bring your Logitech device to HT Logi

You can help with just a Mac and a Logitech device. No coding experience or local build is needed to volunteer.

Search [Issues](https://github.com/hanley-tech/htai-logi/issues) for your model or request first. If you find a match, add your setup or a reproducible example to that thread. Otherwise choose **Issues → New issue** and pick a form below.

## Volunteer to test a device

Choose [Volunteer to test a device](https://github.com/hanley-tech/htai-logi/issues/new?template=01-volunteer.yml). Put the exact model and connection in the title, such as **[Tester] G502 X LIGHTSPEED via USB receiver**. Include your macOS version and a control you want to try. Older and discontinued devices are welcome.

If you want to look up the device ID, follow the [build instructions](README.md#build-on-your-mac) or run `./build.sh --check` from the project folder. Then run `build/htlogi devices`. Copy only the relevant vendor and product ID pair, such as `046D:C099`. If the ID belongs to a receiver, mention the model paired to it. Skip this step if you're unsure.

Watch the thread for a test plan. Start with detection, then check one control at a time. Share what worked, what failed, and how the device was connected. If you try a setting, note its original value so you can restore it. Each model and connection needs its own verification. Volunteering helps us prioritize work and doesn't guarantee a release date.

## Report a bug

Choose [Report a bug](https://github.com/hanley-tech/htai-logi/issues/new?template=02-bug.yml). Include the shortest steps that trigger the problem, what you expected, what happened, and any error text. Mention other device utilities running at the time.

## Request a feature

Choose [Request a feature](https://github.com/hanley-tech/htai-logi/issues/new?template=03-feature.yml). Describe a task you do today and how you'd like it to work. If you can test a change, tick the box on the form.

**Keep personal information private.** Issues and comments are public. Omit contact details, serial numbers, Bluetooth addresses, audio recordings, full logs, and system reports. Check screenshots for personal details before sharing.

## Contribute code

Read the [technical design](docs/techdesign.md) and [build and test notes](AGENTS.md). Run `./build.sh --check` to compile the app and run hardware-independent checks. Keep each pull request focused. Link the issue, summarize how you tested, and distinguish simulated results from checks on real hardware. Leave out signing credentials, build products, and third-party model files.
