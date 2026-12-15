# KeyRinse contributor guide

## Layout

- `src/main.rs` owns the Quartz event tap, session deadline and Escape gesture. `src/watchdog.rs` handles a stalled UI.
- `src/menu.m` owns AppKit views, the main run loop and update scheduling. `build.rs` compiles this bridge for the Cargo target.
- `src/updates.m` is the separate Sparkle helper. `scripts/package.sh` assembles the app, icon and helper. Generated files belong in `target/` or `dist/`.

## Safety and privacy

- Start filtering only on an explicit Start action. Keep the 1, 3 and 5 minute choices, triple Escape, per-event deadlines, interrupted-session cleanup and watchdog tested together.
- The input callback must stay short. Never persist or transmit events, typed text, key codes, pointer positions or screenshots of the desktop.
- Keep input active on errors. Never re-enable a disabled tap automatically. Keep update checks and cleaning mutually exclusive.
- Never grant or reset macOS permissions silently. Ask before live input tests or changing an installed copy. Use the preview to develop UI without input access.
- Keep Sparkle and its library validation exception confined to the updater helper. Never add that exception to the input process. Keep automatic updates opt-in and verify the signed feed, bundle identifier and archive before extraction.

## Verification

Use macOS with Xcode Command Line Tools and stable Rust. Run these from the repo root.

```sh
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
scripts/package.sh
codesign --verify --deep --strict dist/KeyRinse.app
dist/KeyRinse.app/Contents/MacOS/KeyRinse --preview --smoke-test
```

For UI changes, run `scripts/screenshots.sh` after packaging. Inspect both appearances under `docs/screenshots/` and keep README references current. For updater changes, test a first install, a valid upgrade and a tampered feed with disposable copies, isolated bundle identifiers and temporary keys. Never sign test versions newer than production with the release key.

## Releases

- Use GPG-signed commits and annotated signed tags. Keep release versions in Cargo.toml and Cargo.lock aligned. Only push release tags when requested.
- Use `scripts/package.sh --universal` with `aarch64-apple-darwin` and `x86_64-apple-darwin`. Keep Sparkle's version and SHA-256 in sync between `scripts/sparkle.sh` and the isolated signing job.
- Never print, commit or put private keys in arguments. Keep the update key in Keychain and the GitHub Actions secret. Only the public key belongs in `scripts/update-public-key.txt`.
- A tag matching `v<version>` triggers publication. Verify the release ZIP, checksum, architecture slices, nested signatures and signed appcast. Keep Apple code signing, Sparkle update signing and Git commit signing distinct in documentation.

## Permission continuity

Use the [isolated test procedure](docs/permission-continuity.md) to test code identity changes. Never use the production bundle ID for a test reset. The release certificate and Sparkle update key are independent. Keep `KEYRINSE_SIGNING_P12` scoped to the signing step and the public SHA-256 pin in `scripts/release-certificate.sha256`. Do not change the certificate between versions or silently fall back to ad-hoc signing in the publication job. Local builds and CI build artifacts remain ad-hoc signed.
