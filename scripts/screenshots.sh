#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/screenshots
for theme in light dark; do
    dist/KeyRinse.app/Contents/MacOS/KeyRinse --preview --smoke-test "--$theme"
    for view in chooser preview updates; do
        cp "target/$view.png" "docs/screenshots/$view-$theme.png"
    done
done
