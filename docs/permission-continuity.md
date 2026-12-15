# Permission continuity test

On macOS 27.2.1 (Apple Silicon), Accessibility approval survived an in-place replacement of two [CI-built test apps](https://github.com/pybashc/macos-keyboard-cleaner/actions/runs/49606608080). Both were signed with the release certificate. No certificate trust settings were added to the test Mac.

| Step | AXIsProcessTrusted |
| --- | --- |
| Launch build 1 before approval | false |
| Approve build 1 in System Settings and relaunch | true |
| Replace it with build 2 at the same path and launch without prompting | true |
| Launch build 2 again without prompting | true |
| Clear the test app’s approval | false |
| Run the shared recovery function without approving the new prompt | false |

The recovery test produced a new macOS permission prompt. The test entry was cleared afterward. The test app checks only permission status. It never installs a keyboard or mouse filter.

The two arm64 code directory hashes were `e0077eb91e8264dfd4d8b1190bf069f4b7853c21` and `6692fc02c3aa61e34326d1ce9b4bff5b69f71edb`. Both designated requirements matched the same test identifier and leaf certificate. Both certificate fingerprints matched [the release pin](../scripts/release-certificate.sha256).

This tests an update between self-signed builds using a separate identifier. It does not establish continuity for the initial migration from ad-hoc signatures, other macOS versions, certificate rotation or a different privacy service.

## Reproduce

1. Run **Permission continuity fixtures** from the main branch in GitHub Actions. Download the two ZIPs from the same run before the one-day artifact expires.
2. Verify the signatures and pinned certificate before opening either bundle. Extract each ZIP to a separate folder. Copy the first app to a dedicated test path. Keep the name and path identical for both runs.
3. Launch via Finder or Launch Services. The following example assumes that the test bundle is in the working directory. Use a fresh output file for each check.

```sh
out=$(mktemp)
open -n -W --stdout "$out" "$PWD/KeyRinse Permission Test.app" --args --check
cat "$out"
```

4. Run once with `--request` and approve only **KeyRinse Permission Test** in System Settings. Repeat with `--check` until build 1 reports `trusted=1`.
5. Replace the test app with build 2. Run twice with `--check` without approving anything. Record both results.
6. With the tester’s consent, clear only the test app using `tccutil reset Accessibility com.github.pybashc.KeyRinse.PermissionTest`. Optionally run with `--recover` to verify the new approval prompt and clear the test entry again afterward.
