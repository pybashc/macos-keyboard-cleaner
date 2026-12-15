# KeyRinse

A tiny macOS menu bar app for wiping down your keyboard. Click the keyboard icon to start a one-minute countdown. Your mouse and trackpad stay available.

**[Download the latest release](https://github.com/pybashc/macos-keyboard-cleaner/releases/latest)** · macOS 13 or later · Apple Silicon and Intel

## Getting started

1. Download the universal ZIP and its matching SHA-256 file. In the download folder, run `shasum -a 256 -c KeyRinse-0.1.3-universal.zip.sha256` (adjust the version if needed). This checks file integrity. It cannot verify the publisher.
2. Unzip and move KeyRinse.app to a stable location such as Applications. No installer or privileged helper is needed. Builds use an ad-hoc signature without Apple notarization. Gatekeeper may block launch. Review [Apple’s guidance](https://support.apple.com/en-us/102445) or build locally from reviewed source.
3. Open KeyRinse and click its keyboard icon. Choose **Request Access** only if you trust KeyRinse. In **System Settings → Privacy & Security**, find the permission below. Select KeyRinse in the request list or add the app with **+** where available. Reopen if requested, then click again. An update or move may require reauthorization.
4. Start with a blank TextEdit document. Confirm the countdown appears and a letter does nothing before wiping. Stop when the countdown disappears, even if you expected more time.

| macOS version | Permission name |
| --- | --- |
| 13 through 26 | Accessibility |
| 27.0 through 27.2 | Device Control and Data Access |
| 27.3 beta 2 | System & App Protection Override |

[Apple is changing these controls](https://developer.apple.com/news/?id=oqng0zjk). Follow the system prompt on newer versions. KeyRinse does not require Full Disk Access.

| Action | Control |
| --- | --- |
| Start or stop | Click the menu bar icon |
| Finish early | Click **Done cleaning** or tap Esc three times within 1.5 seconds |
| Choose 30, 60 or 120 seconds | Right-click the icon while idle. Selection lasts until quit. |
| Quit | Right-click while idle and select **Quit KeyRinse** |

## What can still happen

KeyRinse filters ordinary key presses, releases, modifier changes and media keys delivered as auxiliary control events across the current desktop session. It covers built-in and external keyboards together. Power, Touch ID, hardware toggles, system shortcuts and apps reading devices directly can bypass this filter. Modifier state can still affect clicks. Avoid sensitive windows, release held keys before starting and keep clear of the power button.

The app uses a temporary [Quartz event tap](https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate(tap:place:options:eventsofinterest:callback:userinfo:)). It never changes keyboard drivers or system key mappings. A crash ends the process and its tap. If the main thread hangs, macOS can disable the unresponsive tap. A separate timer also exits KeyRinse after three seconds without a response from the countdown while the process is running. It starts only during cleaning and never handles keyboard events. KeyRinse never re-enables it automatically. Each callback also checks a deadline that includes sleep time. Sleep, screen lock, user switching, display changes, Secure Input and lost permission can end a session early. Notifications and filtering vary by system.

**If typing seems stuck**, stop with the mouse, or use Activity Monitor to force quit KeyRinse. Release and tap any held modifiers. If input is still unavailable, use the Apple menu to restart. This is a cleaning aid. Never rely on it as a security lock.

## Privacy

This permission grants broad control of your Mac. KeyRinse checks held-key state before starting and compares key releases with Escape during cleaning. It checks system-event subtype for media controls. It stores timing and a count of Escape releases in memory. No text capture, keystroke history, telemetry, networking, login item or background service. To uninstall, quit, remove the permission and delete the app.

## Build and verify

Install recent stable Rust and Xcode Command Line Tools. The filter and session logic are Rust with a native Objective-C AppKit interface. There are no third-party Cargo dependencies.

```sh
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
scripts/package.sh
dist/KeyRinse.app/Contents/MacOS/KeyRinse --preview --smoke-test
```

The smoke test displays a nonblocking preview and writes an image of the panel to target/preview.png. For both architectures install both Rust targets with rustup and run `scripts/package.sh --universal`.

Before relying on a build, manually check permission denial, normal typing after expiry, each early exit, sleep/wake, Secure Input, external keyboards and force quit in a disposable session. Automated tests pass unposted Quartz events through the filter and check both a stalled countdown and normal shutdown in child processes without taking over the keyboard.

Push a tag matching the Cargo version (for example `v0.1.3`) to publish. GitHub Actions tests and builds on macOS, checks both architectures and verifies the extracted signature. Only the separate release job gets write access. It publishes the archive and checksum.
