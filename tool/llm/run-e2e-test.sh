#!/usr/bin/env bash
# Emulator-free end-to-end test runner: builds host libphr_llm and runs Dart + C++ tests against a real GGUF model.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$repo_root/build/llm-test"
model_arg="smollm2"
use_corpus=0
use_vulkan=0
skip_cpp=0

usage() {
  cat <<'EOF'
Usage: tool/llm/run-e2e-test.sh [options]
  --model <smollm2|qwen1.5b|qwen3b|gemma3n|/path/to/model.gguf>  (default: smollm2)
  --corpus    Enable PHR_LLM_E2E_CORPUS=1 accuracy checks
  --vulkan    Build with PHR_LLM_VULKAN=ON (enables Lavapipe fallback when no GPU is present)
  --skip-cpp  Skip running native grammar_test before Dart E2E tests
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --model) model_arg="${2:?Missing value for --model}"; shift 2 ;;
    --corpus) use_corpus=1; shift ;;
    --vulkan) use_vulkan=1; shift ;;
    --skip-cpp) skip_cpp=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

CMAKE="${CMAKE:-$(command -v cmake || true)}"
if [[ -z "$CMAKE" ]]; then
  CMAKE="$(ls -d "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"/cmake/*/bin/cmake 2>/dev/null | tail -1 || true)"
fi
[[ -x "$CMAKE" ]] || { echo "cmake not found; set CMAKE=/path/to/cmake" >&2; exit 2; }

mkdir -p "$work"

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
  local dest="$work/$file"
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

cmake_args=(
  -DCMAKE_BUILD_TYPE=Release
  -DPHR_LLM_BUILD_TEST=ON
  -DPHR_LLM_BUILD_SHARED=ON
)
if [[ "$use_vulkan" -eq 1 ]]; then
  cmake_args+=(-DPHR_LLM_VULKAN=ON)
  export PHR_LLM_ALLOW_SOFTWARE_VK="${PHR_LLM_ALLOW_SOFTWARE_VK:-1}"
fi
if [[ "${PHR_USE_CCACHE:-0}" == "1" ]] && command -v ccache >/dev/null 2>&1; then
  cmake_args+=(-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache)
fi

"$CMAKE" -S "$repo_root/native/llm" -B "$work/cmake" "${cmake_args[@]}"
targets=(phr_llm_shared)
if [[ "$skip_cpp" -eq 0 ]]; then
  targets+=(grammar_test)
fi
"$CMAKE" --build "$work/cmake" --target "${targets[@]}" -j"${JOBS:-8}"

if [[ -f "$work/cmake/libphr_llm.so" ]]; then
  lib_path="$work/cmake/libphr_llm.so"
elif [[ -f "$work/cmake/libphr_llm.dylib" ]]; then
  lib_path="$work/cmake/libphr_llm.dylib"
else
  echo "Built libphr_llm shared library not found in $work/cmake" >&2
  exit 4
fi

if [[ "$skip_cpp" -eq 0 ]]; then
  "$work/cmake/grammar_test" "$model_path" "$work/schema.json" "$repo_root/native/llm/test/fixtures/lab_page.txt"
fi

export PHR_LLM_E2E_LIB="$lib_path"
export PHR_LLM_E2E_MODEL="$model_path"
if [[ "$use_corpus" -eq 1 ]]; then
  export PHR_LLM_E2E_CORPUS=1
fi

cd "$repo_root"
flutter test test/features/parsing/native_llm_pipeline_e2e_test.dart
