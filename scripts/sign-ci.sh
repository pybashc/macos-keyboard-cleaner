#!/bin/bash
# Run only on a disposable GitHub-hosted Mac. Never install trust on a user's Mac.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
[[ ${GITHUB_REPOSITORY:-} == pybashc/macos-keyboard-cleaner ]]
[[ ${GITHUB_REF:-} == refs/tags/v* || ( ${GITHUB_EVENT_NAME:-} == workflow_dispatch && ${GITHUB_REF:-} == refs/heads/main ) ]]
[[ $# -gt 0 && -n ${KEYRINSE_SIGNING_P12:-} ]]
umask 077
payload=$KEYRINSE_SIGNING_P12
unset KEYRINSE_SIGNING_P12
work=$(mktemp -d "$RUNNER_TEMP/keyrinse.XXXXXX")
chain="$work/signing.keychain-db"
cleanup() {
    sudo security remove-trusted-cert -d "$work/cert.der" >/dev/null 2>&1 || true
    security delete-keychain "$chain" >/dev/null 2>&1 || true
    rm -f "$work/identity.p12" "$work/import.p12" "$work/repack.pem" "$work/cert.der" "$work/cert.pem"
}
trap cleanup EXIT
printf '%s' "$payload" | base64 -D > "$work/identity.p12"
unset payload
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$chain"
security unlock-keychain -p "$password" "$chain"
# macOS Security.framework can reject a PKCS#12 with an empty password.
# Rewrap in the runner's random password with the same certificate and key.
crypto="$(brew --prefix openssl@3)/bin/openssl"
TEMP_PASSWORD="$password" "$crypto" pkcs12 -legacy -in "$work/identity.p12" -passin pass: \
    -passout env:TEMP_PASSWORD -out "$work/repack.pem"
TEMP_PASSWORD="$password" "$crypto" pkcs12 -export -in "$work/repack.pem" -passin env:TEMP_PASSWORD -keypbe PBE-SHA1-3DES \
        -certpbe PBE-SHA1-3DES -macalg sha1 -passout env:TEMP_PASSWORD -out "$work/import.p12"
security import "$work/import.p12" -k "$chain" -P "$password" -T /usr/bin/codesign
rm -f "$work/import.p12" "$work/repack.pem"
rm -f "$work/identity.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$chain" >/dev/null
unset password
security find-certificate -c 'KeyRinse Release Signing' -p "$chain" > "$work/cert.pem"
openssl x509 -in "$work/cert.pem" -outform der -out "$work/cert.der"
echo "$(cat scripts/release-certificate.sha256)  $work/cert.der" | shasum -a 256 -c -
# codesign needs local code-signing trust on the temporary signer only.
sudo security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain "$work/cert.der"
identity=$(shasum -a 1 "$work/cert.der" | awk '{print $1}')
sign_bundle() {
    local app=$1 id=$2
    shift 2
    [[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$id" ]]
    local requirement="identifier \"$id\" and certificate leaf = H\"$identity\""
    codesign --force --options runtime --timestamp=none --keychain "$chain" --sign "$identity" \
        -r="designated => $requirement" "$@" "$app"
    codesign --verify --all-architectures --strict --deep -R="$requirement" "$app"
    codesign -d -r- "$app"
}
for bundle in "$@"; do
    case "$bundle" in
        */KeyRinse.app)
            sign_bundle "$bundle/Contents/Helpers/KeyRinse Updates.app" com.github.pybashc.KeyRinse.Updates --entitlements scripts/updater.entitlements
            sign_bundle "$bundle" com.github.pybashc.KeyRinse ;;
        */KeyRinse\ Permission\ Test.app)
            sign_bundle "$bundle" com.github.pybashc.KeyRinse.PermissionTest ;;
        *) exit 1 ;;
    esac
done
