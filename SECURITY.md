# Security

Report unexpected input retention, permission issues or release tampering privately through GitHub’s Security tab if private reporting is available. Otherwise ask for a private contact in an issue without disclosing sensitive details. Include the app version, macOS version and a minimal reproduction using dummy input. Omit passwords, actual typed text, personal paths, screen recordings and raw event logs.

Review KeyRinse’s permissions after upgrades. Remove it immediately if a build behaves unexpectedly. Download only from this repository’s releases or build reviewed source locally. An ad-hoc signature and a checksum hosted with the archive do not authenticate the developer.

## Update trust

Automatic updates are off by default. The separate Sparkle helper uses an HTTPS feed on GitHub Releases. It requires a signed feed for the KeyRinse bundle identifier and a signed archive before extraction. The embedded Ed25519 public key is in `scripts/update-public-key.txt`. The private key is held in the maintainer’s Keychain and GitHub Actions secrets. Protect access to the repository, release tags and workflow edits accordingly.

The main process uses the hardened runtime with library validation. Only the updater helper has a library validation exception to load the pinned Sparkle framework under ad-hoc signing. The helper does not request keyboard control. Do not grant it input permissions. If you suspect a compromised release or update key, disable automatic updates, quit the app, remove input access and report the issue privately.
