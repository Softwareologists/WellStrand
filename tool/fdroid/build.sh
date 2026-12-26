#!/usr/bin/env bash
# Builds the unsigned F-Droid APK: no ML Kit, PDFium and SQLCipher compiled
# from source. The F-Droid recipe and the release workflow both run this script.
#
# Usage: tool/fdroid/build.sh <flutter-sdk-dir>
#
# Environment:
#   ANDROID_NDK_HOME or ANDROID_NDK_ROOT  NDK matching ANDROID_NDK_VERSION in pins.env
#   FDROID_NATIVE_DIR                     where native sources are built
#                                         (default: <repo>/build/fdroid-native)
#
# Output: build/app/outputs/flutter-apk/app-release.apk
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_root"
# shellcheck source=pins.env
source tool/fdroid/pins.env

flutter_sdk=${1:?Usage: tool/fdroid/build.sh <flutter-sdk-dir>}
flutter="$flutter_sdk/bin/flutter"
dart="$flutter_sdk/bin/dart"
native_dir=${FDROID_NATIVE_DIR:-$repo_root/build/fdroid-native}
reuse_prebuilt=${FDROID_REUSE_PREBUILT:-0}
ndk=${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}

log() { printf '\n==> %s\n' "$*"; }

check_toolchain() {
  local flutter_version
  "$flutter" --version >&2
  flutter_version=$("$flutter" --version --machine | python3 -c 'import json,sys; print(json.load(sys.stdin)["frameworkVersion"])')
  if [[ "$flutter_version" != "$FLUTTER_VERSION" ]]; then
    echo "Flutter $FLUTTER_VERSION required, found $flutter_version." >&2
    exit 1
  fi
  if [[ -z "$ndk" ]] || ! grep -q "Pkg.Revision = $ANDROID_NDK_VERSION" "$ndk/source.properties" 2>/dev/null; then
    echo "NDK $ANDROID_NDK_VERSION required at $ndk." >&2
    exit 1
  fi
  export ANDROID_NDK_HOME=$ndk ANDROID_NDK_ROOT=$ndk
  check_llama_cpp
}

check_llama_cpp() {
  local dir=third_party/llama.cpp head
  if [[ ! -f "$dir/CMakeLists.txt" ]]; then
    echo "$dir is not checked out; run git submodule update --init." >&2
    exit 1
  fi
  if [[ "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true)" == "$(cd "$dir" && pwd)" ]]; then
    head=$(git -C "$dir" rev-parse HEAD)
    if [[ "$head" != "$LLAMA_CPP_COMMIT" ]]; then
      echo "llama.cpp $LLAMA_CPP_TAG ($LLAMA_CPP_COMMIT) required, found $head." >&2
      exit 1
    fi
  else
    echo "No git metadata for $dir; its commit cannot be checked against $LLAMA_CPP_TAG." >&2
  fi
}

locked_version() {
  python3 - "$1" <<'EOF'
import re, sys
lock = open('pubspec.lock').read()
m = re.search(rf'^  {re.escape(sys.argv[1])}:\n(?:    .*\n)*?    version: "([^"]+)"', lock, re.M)
print(m.group(1))
EOF
}

prepare_source() {
  log 'Removing ML Kit'
  tool/fdroid/strip-ocr.sh

  log 'Pointing the sqlite3 hook at the source-built SQLCipher'
  python3 - "$native_dir/sqlcipher-out" <<'EOF'
import sys
path = 'pubspec.yaml'
text = open(path).read()
old = "    sqlite3:\n      source: sqlcipher\n"
new = (
    "    sqlite3:\n"
    "      source:\n"
    "        android: test-sqlcipher4\n"
    "        default: sqlcipher\n"
    f"      directory: {sys.argv[1]}/\n"
)
if text.count(old) != 1:
    sys.exit('build.sh: expected the sqlite3 sqlcipher user_define in pubspec.yaml')
open(path, 'w').write(text.replace(old, new))
EOF

  log 'Fetching packages into the build-local pub cache'
  export PUB_CACHE="$repo_root/.pub-cache"
  "$flutter" config --no-analytics >/dev/null
  "$flutter" pub get --enforce-lockfile

  log 'Patching build hooks'
  python3 tool/fdroid/patch_hooks.py "$PUB_CACHE" pubspec.lock "$native_dir/pdfium-binaries" "$PDFIUM_BRANCH"
}

build_sqlcipher() {
  local sqlite3_version src openssl_version openssl_url tarball checksum_line
  if [[ "$reuse_prebuilt" == "1" && -f "$native_dir/sqlcipher-out/.ready" ]] &&
    compgen -G "$native_dir/sqlcipher-out/libsqlcipher4.*.android.so" >/dev/null; then
    log 'Reusing cached SQLCipher libraries'
    return 0
  fi
  sqlite3_version=$(locked_version sqlite3)
  src="$native_dir/sqlite3.dart"
  log "Building SQLCipher from sqlite3.dart tag sqlite3-$sqlite3_version"
  rm -rf "$src" "$native_dir/sqlcipher-out"
  git clone --quiet --depth 1 --branch "sqlite3-$sqlite3_version" https://github.com/simolus3/sqlite3.dart.git "$src"
  (
    cd "$src"
    openssl_version=$(tr -d '[:space:]' < tool/openssl_version)
    openssl_url="https://github.com/openssl/openssl/releases/download/openssl-$openssl_version/openssl-$openssl_version.tar.gz"
    tarball="$native_dir/downloads/openssl-$openssl_version.tar.gz"
    mkdir -p "$native_dir/downloads"
    curl -fsSL --retry 3 -o "$tarball.sha256" "$openssl_url.sha256"
    checksum_line="$(awk '{print $1}' "$tarball.sha256")  $tarball"
    if ! sha256sum -c - <<< "$checksum_line" >/dev/null 2>&1; then
      curl -fsSL --retry 3 -o "$tarball" "$openssl_url"
      sha256sum -c - <<< "$checksum_line"
    fi
    tar -xzf "$tarball"
    mv "openssl-$openssl_version" openssl-src
    "$dart" pub get
    "$dart" run tool/compile/download_sqlite.dart
    "$dart" run tool/compile/build_openssl.dart android
    "$dart" run tool/compile/build_sqlite.dart android
  )
  mkdir -p "$native_dir/sqlcipher-out"
  cp "$src"/sqlite-compiled/libsqlcipher4.*.android.so "$native_dir/sqlcipher-out/"
  touch "$native_dir/sqlcipher-out/.ready"
}

build_pdfium() {
  local src="$native_dir/pdfium-binaries" out="$native_dir/pdfium-out" abi all_present
  if [[ "$reuse_prebuilt" == "1" && -f "$out/.ready" ]]; then
    all_present=1
    for abi in $PDFIUM_ABIS; do
      if [[ ! -f "$out/pdfium-android-$abi.tgz" ]]; then
        all_present=0
        break
      fi
    done
    if [[ "$all_present" == "1" ]]; then
      log "Reusing cached PDFium $PDFIUM_BRANCH archives"
      mkdir -p "$src"
      cp "$out"/pdfium-android-*.tgz "$src/"
      return 0
    fi
  fi
  log "Building PDFium $PDFIUM_BRANCH"
  rm -rf "$src"
  git clone --quiet --depth 1 --branch "$PDFIUM_BRANCH" https://github.com/bblanchon/pdfium-binaries.git "$src"
  (
    cd "$src"
    export PDFium_BRANCH=$PDFIUM_BRANCH PDFium_VERSION=$PDFIUM_VERSION
    sed -i 's|sudo |echo |g' steps/01-install.sh
    echo 'sed -i "s|  sys.exit(main())|  sys.exit(0)|g" pdfium/build/install-build-deps.py' >> steps/02-checkout.sh
    truncate -s 0 steps/09-test.sh
    for abi in $PDFIUM_ABIS; do
      ./build.sh -b "$PDFIUM_BRANCH" android "$abi"
    done
  )
  rm -rf "$out"
  mkdir -p "$out"
  cp "$src"/pdfium-android-*.tgz "$out/"
  touch "$out/.ready"
}

build_apk() {
  log 'Building the APK'
  "$flutter" build apk --release
}

check_toolchain
mkdir -p "$native_dir"
build_sqlcipher
build_pdfium
prepare_source
build_apk
