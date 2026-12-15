# KeyRinse

A tiny macOS menu bar app for wiping down your keyboard, mouse and trackpad. Click the keyboard icon, pick **1, 3 or 5 minutes**, then choose **Start cleaning**. Opening the menu alone leaves input active.

**Tap Esc three times quickly to unlock early.** Mouse clicks are blocked during cleaning. If your keyboard has no Escape key, wait for the countdown to finish.

**[Download the latest release](https://github.com/pybashc/macos-keyboard-cleaner/releases/latest)** · macOS 13 or later · Apple Silicon and Intel

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/chooser-dark.png">
    <img width="32%" alt="Choose the cleaning time" src="docs/screenshots/chooser-light.png">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/preview-dark.png">
    <img width="32%" alt="Countdown with early unlock instructions" src="docs/screenshots/preview-light.png">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/updates-dark.png">
    <img width="32%" alt="Opt-in automatic updates" src="docs/screenshots/updates-light.png">
  </picture>
</p>

[All six screenshots](docs/screenshots) · Captured from the native app in preview mode.

## Getting started

1. Download the universal ZIP and its matching SHA-256 file. In the download folder, run `shasum -a 256 -c KeyRinse-0.3.1-universal.zip.sha256` (adjust the version if needed). This checks file integrity. It cannot verify the publisher.
2. Unzip the download, move **KeyRinse.app** to **Applications**, then double-click it. KeyRinse is self-signed and hasn’t been notarized by Apple.
3. **If macOS can’t verify KeyRinse** and you trust the download, dismiss the alert. Go to **Apple menu → System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to KeyRinse. Authenticate if asked, then click **Open**. If the button is missing, try opening the app again first. Stop if macOS says the app is damaged or will harm your Mac. [Apple’s guidance](https://support.apple.com/en-us/102445)
4. Click the keyboard icon in the menu bar. Pick a duration and click **Start cleaning**. Choose **Request Access** only if you trust KeyRinse. In **System Settings → Privacy & Security**, find the permission below. Select KeyRinse in the request list or add the app with **+** where available. Reopen if requested, then click again. An update or move may require reauthorization.
5. Start with a blank TextEdit document. Confirm the countdown appears and typing and clicking have no effect before wiping. Stop when the countdown disappears, even if you expected more time.

| macOS version | Permission name |
| --- | --- |
| 13 through 26 | Accessibility |
| 27.0 through 27.2 | Device Control and Data Access |
| 27.3 beta 2 | System & App Protection Override |

[Apple is changing these controls](https://developer.apple.com/news/?id=oqng0zjk). Follow the system prompt on newer versions. KeyRinse does not require Full Disk Access.

| Action | Control |
| --- | --- |
| Choose a duration | Click the menu bar icon and select 1, 3 or 5 minutes |
| Block keyboard and pointer input | Click **Start cleaning** |
| Finish early | Tap Esc three times within 1.5 seconds |
| Quit | Click the power icon in the chooser |

## Updates

Open the keyboard menu and click the **gear**. Choose **Check for updates** for a one-time check or turn on **Automatic updates**. The switch is off by default. When enabled, KeyRinse checks GitHub about once a day while running and idle. [Sparkle](https://sparkle-project.org/) verifies the signed feed and ZIP, then stages eligible updates for installation when you quit. Cleaning and update checks cannot run together.

**Coming from v0.2.0 or earlier?** Install v0.3.0 or later manually once. Moving from an ad-hoc build to the self-signed version changes the signing identity. You may need to approve input access again. Sparkle verifies the update but cannot carry forward a macOS permission.

## If KeyRinse keeps asking after an update

In a [macOS 27.2.1 test](docs/permission-continuity.md), approval survived an update between two builds signed with the same release certificate. Other versions of macOS may behave differently. An enabled switch can belong to an earlier build. macOS checks [the app’s code identity](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) when evaluating the permission. A self-signed certificate is not an Apple Developer ID. Do not install or trust a root certificate to use this app.

1. Choose **Start cleaning**. If KeyRinse is already listed as enabled but access fails, click **Reset & Request Again**. This clears only KeyRinse’s Accessibility decision and requests a fresh one.
2. Approve KeyRinse in System Settings. The app cannot do this on your behalf. Reopen it if macOS asks. Test with **1 min** and tap Esc three times quickly to unlock.
3. If the reset fails, quit KeyRinse and remove its old entry with **−** under the permission listed above. Reopen the installed copy and choose **Request Access**.

## What can still happen

KeyRinse filters ordinary key presses, releases, modifier changes and media keys delivered as auxiliary control events across the current desktop session. It covers built-in and external keyboards together. Mouse and trackpad movement events, clicks, drags, extra buttons and scrolling are filtered too. System gestures, visible cursor movement, power, Touch ID, hardware toggles, system shortcuts and apps reading devices directly can bypass this filter. Avoid sensitive windows, release held keys and mouse buttons before starting and keep clear of the power button.

The app uses a temporary [Quartz event tap](https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate(tap:place:options:eventsofinterest:callback:userinfo:)). It never changes keyboard drivers or system key mappings. A crash ends the process and its tap. If the main thread hangs, macOS can disable the unresponsive tap. A separate timer also exits KeyRinse after three seconds without a response from the countdown while the process is running. It starts only during cleaning and never handles keyboard events. KeyRinse never re-enables it automatically. Each callback also checks a deadline that includes sleep time. Sleep, screen lock, user switching, display changes, Secure Input and lost permission can end a session early. Notifications and filtering vary by system.

**If input seems stuck**, tap Esc three times quickly or wait for the countdown (at most five minutes). If the pointer is available, you can also use Activity Monitor to force quit KeyRinse. Release and tap any held modifiers. If input is still unavailable, use the Apple menu to restart. This is a cleaning aid. Never rely on it as a security lock.

## Privacy

This permission grants broad control of your Mac. KeyRinse checks held-key and mouse-button state before starting and compares key releases with Escape during cleaning. It checks system-event subtype for media controls. It stores timing and a count of Escape releases in memory. There is no text capture, keystroke history, telemetry or login item. The only network feature is optional updates. GitHub receives standard request information such as IP address and updater version. No input data is shared with the updater. Update preferences and last-check timing are stored locally. To uninstall, quit, remove the permission and delete the app.

## Build and verify

Install recent stable Rust and Xcode Command Line Tools. The filter and session logic are Rust with a native Objective-C AppKit interface. There are no third-party Cargo dependencies. Packaging downloads and checks a pinned Sparkle release for the isolated update helper.

```sh
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
scripts/package.sh
dist/KeyRinse.app/Contents/MacOS/KeyRinse --preview --smoke-test
```

The smoke test exercises all three durations and the Updates view without blocking input or checking the network. Run `scripts/screenshots.sh` to refresh both appearances. For both architectures install both Rust targets with rustup and run `scripts/package.sh --universal`.

Before relying on a build, manually check permission denial, normal typing after expiry, each early exit, sleep/wake, Secure Input, external keyboards and force quit in a disposable session. Automated tests pass unposted Quartz events through the filter and check both a stalled countdown and normal shutdown in child processes without taking over the keyboard.

Push a tag matching the Cargo version (for example `v0.3.1`) to publish. GitHub Actions tests and builds on macOS, checks both architectures and verifies the extracted signature. Only the separate release job gets write access. It publishes the archive, checksum and signed appcast. Forks must configure their own feed URL, update key, release certificate and repository guard in the signing script. See [AGENTS.md](AGENTS.md) and [SECURITY.md](SECURITY.md).
