#!/usr/bin/env bash
# Runs the `build` job of .github/workflows/release.yml in a container with
# nektos/act, signing with a throwaway keystore, so release-only steps are
# exercised before a tag is pushed.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${RELEASE_RUNNER_IMAGE:-localhost/wellstrand-release-runner:24.04}"
JOB="${RELEASE_JOB:-build}"
TAG=""
REBUILD_IMAGE=0

usage() {
  echo "Usage: $0 [--tag vX.Y.Z] [--rebuild-image] [-- <extra act args>]"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      TAG="${2:?--tag needs a value}"
      shift 2
      ;;
    --rebuild-image)
      REBUILD_IMAGE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done

for bin in act keytool; do
  command -v "$bin" >/dev/null || { echo "ERROR: $bin not found on PATH" >&2; exit 1; }
done

if command -v podman >/dev/null; then
  ENGINE=podman
  if [[ -z "${DOCKER_HOST:-}" ]]; then
    export DOCKER_HOST="unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock"
  fi
elif command -v docker >/dev/null; then
  ENGINE=docker
else
  echo "ERROR: podman or docker is required" >&2
  exit 1
fi

if [[ -z "$TAG" ]]; then
  version="$(sed -nE 's/^version:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' "$ROOT_DIR/pubspec.yaml")"
  TAG="v$version"
fi

# validate-version.sh and the changelist step resolve the tag with git, so it
# must exist locally; act checks out the working tree, not the tag.
if ! git -C "$ROOT_DIR" rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "ERROR: tag $TAG does not exist locally (create it with: git tag $TAG)" >&2
  exit 1
fi

if [[ "$REBUILD_IMAGE" -eq 1 ]] || ! "$ENGINE" image inspect "$IMAGE" >/dev/null 2>&1; then
  "$ENGINE" build -t "$IMAGE" -f "$ROOT_DIR/tool/release/local-runner/Containerfile" \
    "$ROOT_DIR/tool/release/local-runner"
fi

WORK_DIR="$(mktemp -d -t wellstrand-local-release-XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

STORE_PASS="local-release-only"
keytool -genkeypair -noprompt -keystore "$WORK_DIR/local.jks" -storetype JKS \
  -alias local -keyalg RSA -keysize 2048 -validity 1 \
  -storepass "$STORE_PASS" -keypass "$STORE_PASS" \
  -dname "CN=WellStrand local release check" >/dev/null 2>&1

{
  printf 'ANDROID_KEYSTORE_BASE64=%s\n' "$(base64 -w0 "$WORK_DIR/local.jks")"
  printf 'ANDROID_KEYSTORE_PASSWORD=%s\n' "$STORE_PASS"
  printf 'ANDROID_KEY_ALIAS=local\n'
  printf 'ANDROID_KEY_PASSWORD=%s\n' "$STORE_PASS"
} >"$WORK_DIR/secrets.env"

printf '{"ref":"refs/tags/%s","ref_type":"tag"}\n' "$TAG" >"$WORK_DIR/event.json"

ARTIFACT_DIR="$ROOT_DIR/build/local-release/artifacts"
CACHE_DIR="$ROOT_DIR/build/local-release/cache"
mkdir -p "$ARTIFACT_DIR" "$CACHE_DIR"

# act only copies the working tree when checkout has no `ref`; with one it
# clones from GitHub over the workspace, so run a copy of the workflow without it.
# act's artifact server rejects the mime_type field upload-artifact@v7 sends.
sed -E -e '/^[[:space:]]+ref: \$\{\{ format\(/d' \
  -e 's#actions/upload-artifact@v7#actions/upload-artifact@v4#' \
  "$ROOT_DIR/.github/workflows/release.yml" >"$WORK_DIR/release.yml"

cd "$ROOT_DIR"
act push \
  --workflows "$WORK_DIR/release.yml" \
  --job "$JOB" \
  --eventpath "$WORK_DIR/event.json" \
  --secret-file "$WORK_DIR/secrets.env" \
  --platform "ubuntu-24.04=$IMAGE" \
  --pull=false \
  --artifact-server-path "$ARTIFACT_DIR" \
  --cache-server-path "$CACHE_DIR" \
  "$@"

echo "==> Local release build for $TAG passed; artifacts in $ARTIFACT_DIR"
