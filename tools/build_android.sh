#!/usr/bin/env bash
# Builds the signed app at build/android/100days.apk. Usage: tools/build_android.sh <folder with the signing key>
# The folder holds 100days-release.keystore and a README.txt with a "Password: ..." line. Keep it out of this public repository.
# Raise version/code in export_presets.cfg before every new version, or phones refuse the update.
set -euo pipefail
keys=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$keys/100days-release.keystore"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=100days
GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$(sed -n 's/^Password: //p' "$keys/README.txt")
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
mkdir -p build/android
"${GODOT:-godot}" --headless --path . --export-release Android build/android/100days.apk
