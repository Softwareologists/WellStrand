#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
ML_DIR="$ROOT_DIR/assets/ml"
OUT_DIR="$ROOT_DIR/build/ort-minimal"
OUT_AAR="$OUT_DIR/onnxruntime-android-minimal.aar"
ORT_VERSION="${ORT_VERSION:-1.28.0}"
ORT_ABIS="${ORT_ABIS:-arm64-v8a armeabi-v7a x86_64}"
ORT_MIN_API="${ORT_MIN_API:-28}"
ORT_TARGET_API="${ORT_TARGET_API:-35}"

CONVERT_ONLY=0
PRUNE_ONNX=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --convert-only)
      CONVERT_ONLY=1
      shift
      ;;
    --prune-onnx)
      PRUNE_ONNX=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--convert-only] [--prune-onnx]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

MODELS=(loinc_encoder_int8 tier1_tagger_int8)

mkdir -p "$OUT_DIR"
WORK_DIR="$(mktemp -d -t wellstrand-ort-XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

MODELS_WORK="$WORK_DIR/models"
mkdir -p "$MODELS_WORK"

for name in "${MODELS[@]}"; do
  src="$ML_DIR/$name.onnx"
  if [[ ! -f "$src" ]]; then
    echo "ERROR: Missing ONNX model: $src" >&2
    exit 1
  fi
  cp "$src" "$MODELS_WORK/$name.onnx"
done

echo "==> Converting ONNX models to .ort format (with type reduction)"
python3 -m onnxruntime.tools.convert_onnx_models_to_ort \
  --optimization_style Fixed \
  --enable_type_reduction \
  "$MODELS_WORK"

for name in "${MODELS[@]}"; do
  if [[ ! -f "$MODELS_WORK/$name.ort" ]]; then
    echo "ERROR: Expected converted model not found: $MODELS_WORK/$name.ort" >&2
    exit 1
  fi
  cp "$MODELS_WORK/$name.ort" "$ML_DIR/$name.ort"
  if [[ "$PRUNE_ONNX" -eq 1 ]]; then
    rm -f "$ML_DIR/$name.onnx"
  fi
done

if [[ "$CONVERT_ONLY" -eq 1 ]]; then
  if [[ ! -f "$OUT_AAR" ]]; then
    echo "ERROR: --convert-only set, but minimal AAR not found at $OUT_AAR" >&2
    exit 1
  fi
  echo "==> Converted .ort models using existing AAR: $OUT_AAR"
  exit 0
fi

# --enable_type_reduction makes the converter write required_operators_and_types.config.
OP_CONFIG="$MODELS_WORK/required_operators_and_types.config"
if [[ ! -f "$OP_CONFIG" ]]; then
  echo "ERROR: Required operators config was not generated at $OP_CONFIG" >&2
  ls -la "$MODELS_WORK" >&2
  exit 1
fi
cp "$OP_CONFIG" "$OUT_DIR/required_operators.config"

: "${ANDROID_HOME:?ANDROID_HOME must point to the Android SDK}"
: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the Android NDK}"

ORT_SRC="$OUT_DIR/onnxruntime-src"
if [[ ! -d "$ORT_SRC/.git" ]]; then
  echo "==> Cloning ONNX Runtime v$ORT_VERSION"
  git clone --depth 1 --branch "v$ORT_VERSION" --recursive \
    https://github.com/microsoft/onnxruntime.git "$ORT_SRC"
fi

BUILD_SETTINGS="$WORK_DIR/build_settings.json"
ORT_ABIS="$ORT_ABIS" ORT_MIN_API="$ORT_MIN_API" ORT_TARGET_API="$ORT_TARGET_API" \
  python3 - "$BUILD_SETTINGS" <<'PY'
import json, os, sys

# Schema: onnxruntime tools/ci_build/github/android/build_aar_package.py
# (_parse_build_settings); build.py flags are only accepted via build_params.
settings = {
    "build_abis": os.environ["ORT_ABIS"].split(),
    "android_min_sdk_version": int(os.environ["ORT_MIN_API"]),
    "android_target_sdk_version": int(os.environ["ORT_TARGET_API"]),
    "build_params": [
        "--android",
        "--parallel",
        "--cmake_generator=Ninja",
        "--build_java",
        "--build_shared_lib",
        "--skip_tests",
        "--minimal_build=extended",
        "--disable_ml_ops",
        "--disable_exceptions",
        "--enable_reduced_operator_type_support",
        "--cmake_extra_defines=onnxruntime_BUILD_UNIT_TESTS=OFF",
        "--cmake_extra_defines=ANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON",
        "--cmake_extra_defines=CMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384",
    ],
}
if os.geteuid() == 0:
    settings["build_params"].append("--allow_running_as_root")
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(settings, f, indent=2)
PY

ORT_BUILD_DIR="$OUT_DIR/ort-build"
mkdir -p "$ORT_BUILD_DIR"

echo "==> Building minimal ONNX Runtime Android AAR (v$ORT_VERSION)"
python3 "$ORT_SRC/tools/ci_build/github/android/build_aar_package.py" \
  --android_sdk_path "$ANDROID_HOME" \
  --android_ndk_path "$ANDROID_NDK_HOME" \
  --build_dir "$ORT_BUILD_DIR" \
  --config MinSizeRel \
  --include_ops_by_config "$OUT_DIR/required_operators.config" \
  "$BUILD_SETTINGS"

BUILT_AAR="$(find "$ORT_BUILD_DIR/aar_out" -type f -name 'onnxruntime*.aar' | head -n 1 || true)"
if [[ -z "$BUILT_AAR" ]]; then
  echo "ERROR: Built ONNX Runtime AAR not found under $ORT_BUILD_DIR" >&2
  exit 1
fi
cp "$BUILT_AAR" "$OUT_AAR"

echo "==> Verifying 16 KB ELF alignment inside $OUT_AAR"
ORT_ABIS="$ORT_ABIS" python3 - "$OUT_AAR" <<'PY'
import os, struct, sys, zipfile

aar_path = sys.argv[1]
issues = []
with zipfile.ZipFile(aar_path) as z:
    for abi in os.environ["ORT_ABIS"].split():
        if f"jni/{abi}/libonnxruntime.so" not in z.namelist():
            issues.append(f"jni/{abi}/libonnxruntime.so is missing")
    for info in z.infolist():
        if not info.filename.endswith(".so"):
            continue
        if "arm64-v8a/" not in info.filename and "x86_64/" not in info.filename:
            continue
        data = z.read(info.filename)
        if data[:4] != b"\x7fELF" or data[4] != 2:
            continue
        endian = "<" if data[5] == 1 else ">"
        e_phoff = struct.unpack_from(endian + "Q", data, 32)[0]
        e_phentsize, e_phnum = struct.unpack_from(endian + "HH", data, 54)
        for i in range(e_phnum):
            off = e_phoff + i * e_phentsize
            p_type, _, _, _, _, _, _, p_align = struct.unpack_from(
                endian + "IIQQQQQQ", data, off
            )
            if p_type == 1 and p_align < 16384:
                issues.append(f"{info.filename}: PT_LOAD align={p_align} (<16384)")

if issues:
    for issue in issues:
        print("FAIL:", issue, file=sys.stderr)
    sys.exit(1)
print("OK: all 64-bit native libraries in AAR are 16 KB aligned")
PY

echo "==> Minimal ONNX Runtime AAR ready at $OUT_AAR"
