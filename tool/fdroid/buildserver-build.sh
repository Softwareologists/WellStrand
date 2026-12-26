#!/usr/bin/env bash
# Runs tool/fdroid/build.sh inside the F-Droid buildserver image the way the
# F-Droid recipe does: same build path, user, Java, NDK and Flutter srclib.
# Run as root in registry.gitlab.com/fdroid/fdroidserver:buildserver-trixie
# with the repository mounted at /home/vagrant/build/tech.softwareologists.phr.
set -euo pipefail

app_dir=/home/vagrant/build/tech.softwareologists.phr
flutter_dir=/home/vagrant/build/srclib/flutter
# shellcheck source=pins.env
source "$app_dir/tool/fdroid/pins.env"
export ANDROID_HOME=/opt/android-sdk

extra_pkgs=()
if [[ "${PHR_USE_CCACHE:-0}" == "1" ]]; then
  extra_pkgs+=(ccache)
fi

apt-get update
apt-get install -y sudo openjdk-21-jdk-headless tcl make gcc g++ libc6-dev perl unzip curl git python3 glslc libvulkan-dev spirv-headers "${extra_pkgs[@]}"
update-alternatives --set java /usr/lib/jvm/java-21-openjdk-amd64/bin/java

yes | sdkmanager --licenses >/dev/null || true
sdkmanager "ndk;$ANDROID_NDK_VERSION"

if [[ ! -x "$flutter_dir/bin/flutter" ]]; then
  git clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$flutter_dir"
fi

env_args=(
  HOME=/home/vagrant
  PATH="$PATH"
  ANDROID_HOME="$ANDROID_HOME"
  ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$ANDROID_NDK_VERSION"
)
for var in FDROID_REUSE_PREBUILT PHR_USE_CCACHE CCACHE_DIR CCACHE_MAXSIZE CCACHE_COMPRESS CCACHE_COMPILERCHECK CCACHE_BASEDIR GRADLE_USER_HOME; do
  if [[ -n "${!var:-}" ]]; then
    env_args+=("$var=${!var}")
  fi
done

chown -R vagrant /home/vagrant "$ANDROID_HOME"
sudo --user vagrant env "${env_args[@]}" \
  bash -c "cd '$app_dir' && tool/fdroid/build.sh '$flutter_dir'"
