#!/usr/bin/env bash
# Cross-compiles grammar_test + dynamic backends for Android and runs it on a connected phone via adb (no emulator).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
model_arg="smollm2"
abi="arm64-v8a"
logcat_only=0
remote_dir="/data/local/tmp/phr-llm-bench"

usage() {
  cat <<'EOF'
Usage: tool/llm/adb-bench.sh [options]
  --logcat                                                       Tail PhrLlm and LocalLlmBridge logs from connected phone
  --model <smollm2|qwen1.5b|qwen3b|gemma3n|/path/to/model.gguf>  (default: smollm2)
  --abi <arm64-v8a|x86_64>                                       (default: arm64-v8a)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --logcat) logcat_only=1; shift ;;
    --model) model_arg="${2:?Missing value for --model}"; shift 2 ;;
    --abi) abi="${2:?Missing value for --abi}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

command -v adb >/dev/null || { echo "adb not found on PATH" >&2; exit 2; }

if [[ "$logcat_only" -eq 1 ]]; then
  exec adb logcat -s PhrLlm LocalLlmBridge
fi

ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
[[ -n "$ndk" && -f "$ndk/build/cmake/android.toolchain.cmake" ]] || {
  echo "Set ANDROID_NDK_HOME (or ANDROID_NDK_ROOT) to an Android NDK directory." >&2
  exit 2
}

CMAKE="${CMAKE:-$(command -v cmake || true)}"
if [[ -z "$CMAKE" ]]; then
  CMAKE="$(ls -d "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"/cmake/*/bin/cmake 2>/dev/null | tail -1 || true)"
fi
[[ -x "$CMAKE" ]] || { echo "cmake not found; set CMAKE=/path/to/cmake" >&2; exit 2; }

work="$repo_root/build/llm-adb-$abi"
model_cache="$repo_root/build/llm-test"
mkdir -p "$work" "$model_cache"

resolve_catalog_model() {
  local catalog_id="$1"
  python3 - "$repo_root/lib/features/parsing/domain/local_model_models.dart" "$catalog_id" <<'EOF'
import re, sys

text = open(sys.argv[1], encoding="utf-8").read()
target = sys.argv[2]
m = re.search(
    rf"LocalModelSpec\([^)]*id:\s*'{re.escape(target)}'.*?\);",
    text,
    re.S,
)
if not m:
    sys.exit(f"Model id not found in catalog: {target}")
block = m.group(0)
def field(name):
    fm = re.search(rf"{name}:\s*'([^']+)'", block)
    if not fm:
        sys.exit(f"Missing {name} for {target}")
    return fm.group(1)
print(field("downloadUrl"))
print(field("fileName"))
print(field("sha256"))
EOF
}

ensure_model() {
  local url="$1" file="$2" sha="$3"
  local dest="$model_cache/$file"
  if [[ ! -f "$dest" ]] || ! echo "$sha  $dest" | sha256sum -c --status; then
    curl -fsSL --retry 3 -o "$dest.part" "$url"
    mv "$dest.part" "$dest"
  fi
  echo "$sha  $dest" | sha256sum -c --status || { echo "model SHA-256 mismatch: $dest" >&2; exit 3; }
  model_path="$dest"
}

if [[ -f "$model_arg" ]]; then
  model_path="$(cd "$(dirname "$model_arg")" && pwd)/$(basename "$model_arg")"
else
  case "$model_arg" in
    smollm2)
      # shellcheck source=../../native/llm/test/test_model.env
      source "$repo_root/native/llm/test/test_model.env"
      ensure_model "$TEST_MODEL_URL" "$TEST_MODEL_FILE" "$TEST_MODEL_SHA256"
      ;;
    qwen1.5b|qwen3b|gemma3n)
      case "$model_arg" in
        qwen1.5b) catalog_id="qwen2_5_1_5b_q4" ;;
        qwen3b) catalog_id="qwen2_5_3b_q4" ;;
        gemma3n) catalog_id="gemma_3n_e4b_q4" ;;
      esac
      mapfile -t meta < <(resolve_catalog_model "$catalog_id")
      ensure_model "${meta[0]}" "${meta[1]}" "${meta[2]}"
      ;;
    *)
      echo "Unknown model preset or missing file: $model_arg" >&2
      exit 2
      ;;
  esac
fi

sed -n "/static const String extractionJsonSchema = '''/,/^''';/p" \
  "$repo_root/lib/features/parsing/domain/llm_extraction_json_parser.dart" | sed '1d;$d' > "$work/schema.json"

"$CMAKE" -S "$repo_root/native/llm" -B "$work/cmake" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$abi" \
  -DANDROID_PLATFORM=android-28 \
  -DPHR_LLM_DYNAMIC_BACKENDS=ON \
  -DPHR_LLM_BUILD_TEST=ON
"$CMAKE" --build "$work/cmake" -j"${JOBS:-8}"

adb shell "rm -rf '$remote_dir' && mkdir -p '$remote_dir'"
adb push "$work/cmake/grammar_test" "$remote_dir/"
find "$work/cmake" -type f \( -name 'libggml*.so' -o -name 'libllama*.so' \) -exec adb push {} "$remote_dir/" \;
adb push "$work/schema.json" "$remote_dir/schema.json"
adb push "$repo_root/native/llm/test/fixtures/lab_page.txt" "$remote_dir/lab_page.txt"
model_name="$(basename "$model_path")"
adb push "$model_path" "$remote_dir/$model_name"
adb shell "chmod +x '$remote_dir/grammar_test' && LD_LIBRARY_PATH='$remote_dir' '$remote_dir/grammar_test' '$remote_dir/$model_name' '$remote_dir/schema.json' '$remote_dir/lab_page.txt'"
