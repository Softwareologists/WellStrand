#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT_DIR/tool/ml_bundle_manifest.json"
DEST_DIR="$ROOT_DIR/assets/ml"
STAMP_FILE="$DEST_DIR/.bundle_sha256"

LOCAL_ARCHIVE=""
OPTIONAL=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --local)
      LOCAL_ARCHIVE="${2:-}"
      shift 2
      ;;
    --optional)
      OPTIONAL=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--local <path/to/wellstrand-ml-en-v1.tar.gz>] [--optional]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ ! -f "$MANIFEST" ]]; then
  echo "Manifest not found: $MANIFEST" >&2
  exit 1
fi

read -r BUNDLE_URL EXPECTED_SHA EXPECTED_FILES < <(
  python3 - "$MANIFEST" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
print(m["url"], m["sha256"], ",".join(m["files"]))
PY
)

mkdir -p "$DEST_DIR"

all_present() {
  IFS=',' read -r -a files <<< "$EXPECTED_FILES"
  for f in "${files[@]}"; do
    # Pruned in favor of assets/loinc/loinc_lab_subset.tsv.gz to avoid bundling LOINC metadata twice.
    [[ "$f" == "loinc_index_meta.json.gz" ]] && continue
    [[ -f "$DEST_DIR/$f" ]] || return 1
  done
  return 0
}

if [[ -f "$STAMP_FILE" ]] && [[ "$(cat "$STAMP_FILE")" == "$EXPECTED_SHA" ]] && all_present; then
  rm -f "$DEST_DIR/loinc_index_meta.json.gz"
  echo "ML bundle already present and verified (sha256=$EXPECTED_SHA)"
  exit 0
fi

TMP_ARCHIVE=""
cleanup() {
  if [[ -n "$TMP_ARCHIVE" ]] && [[ -f "$TMP_ARCHIVE" ]]; then
    rm -f "$TMP_ARCHIVE"
  fi
}
trap cleanup EXIT

if [[ -n "$LOCAL_ARCHIVE" ]]; then
  if [[ ! -f "$LOCAL_ARCHIVE" ]]; then
    echo "Local archive not found: $LOCAL_ARCHIVE" >&2
    exit 1
  fi
  ARCHIVE="$LOCAL_ARCHIVE"
  echo "Using local ML bundle: $ARCHIVE"
else
  TMP_ARCHIVE="$(mktemp -t wellstrand-ml-XXXXXX.tar.gz)"
  echo "Downloading ML bundle from $BUNDLE_URL ..."
  if ! curl -fsSL --retry 3 --retry-delay 2 -o "$TMP_ARCHIVE" "$BUNDLE_URL"; then
    if [[ "$OPTIONAL" -eq 1 ]]; then
      echo "WARNING: ML bundle download failed (--optional set); skipping." >&2
      exit 0
    fi
    echo "ERROR: Failed to download ML bundle from $BUNDLE_URL" >&2
    exit 1
  fi
  ARCHIVE="$TMP_ARCHIVE"
fi

if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA="$(sha256sum "$ARCHIVE" | awk '{print $1}')"
else
  ACTUAL_SHA="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
fi

if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
  echo "ERROR: SHA-256 mismatch! expected=$EXPECTED_SHA actual=$ACTUAL_SHA" >&2
  exit 1
fi

tar -xzf "$ARCHIVE" -C "$DEST_DIR"
rm -f "$DEST_DIR/loinc_index_meta.json.gz"

if ! all_present; then
  echo "ERROR: Unpacked archive is missing expected files from manifest." >&2
  exit 1
fi

printf '%s\n' "$EXPECTED_SHA" > "$STAMP_FILE"
echo "Unpacked and verified ML bundle into $DEST_DIR (sha256=$EXPECTED_SHA)"
