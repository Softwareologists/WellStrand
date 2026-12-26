#!/usr/bin/env bash
# Host-side grammar test: downloads the pinned test model into build/llm-test/ and runs it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
work="$root/build/llm-test"
. "$here/test_model.env"

CMAKE="${CMAKE:-$(command -v cmake || true)}"
if [ -z "$CMAKE" ]; then
  CMAKE="$(ls -d "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"/cmake/*/bin/cmake 2>/dev/null | tail -1 || true)"
fi
[ -x "$CMAKE" ] || { echo "cmake not found; set CMAKE=/path/to/cmake" >&2; exit 2; }

mkdir -p "$work"
model="$work/$TEST_MODEL_FILE"
if [ ! -f "$model" ] || ! echo "$TEST_MODEL_SHA256  $model" | sha256sum -c --status; then
  curl -fsSL --retry 3 -o "$model.part" "$TEST_MODEL_URL"
  mv "$model.part" "$model"
fi
echo "$TEST_MODEL_SHA256  $model" | sha256sum -c --status || { echo "test model SHA-256 mismatch" >&2; exit 3; }

sed -n "/static const String extractionJsonSchema = '''/,/^''';/p" \
  "$root/lib/features/parsing/domain/llm_extraction_json_parser.dart" | sed '1d;$d' > "$work/schema.json"

cmake_args=(-DCMAKE_BUILD_TYPE=Release -DPHR_LLM_BUILD_TEST=ON)
if [ "${PHR_USE_CCACHE:-0}" = "1" ] && command -v ccache >/dev/null 2>&1; then
  cmake_args+=(-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache)
fi

"$CMAKE" -S "$root/native/llm" -B "$work/cmake" "${cmake_args[@]}"
"$CMAKE" --build "$work/cmake" --target grammar_test -j"${JOBS:-8}"
"$work/cmake/grammar_test" "$model" "$work/schema.json" "$here/fixtures/lab_page.txt"
