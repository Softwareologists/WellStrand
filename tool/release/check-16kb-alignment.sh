#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <apk-or-aab> [<apk-or-aab>...]" >&2
  exit 2
fi

fail=0
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

check_elf_alignment() {
  local so_path="$1"
  local label="$2"
  local py_out
  py_out=$(python3 - "$so_path" <<'EOF'
import struct, sys

with open(sys.argv[1], "rb") as f:
    data = f.read()

if data[:4] != b"\x7fELF":
    print("OK non-elf")
    sys.exit(0)

ei_class = data[4]
if ei_class != 2:
    print("OK 32-bit")
    sys.exit(0)

endian = "<" if data[5] == 1 else ">"
e_phoff = struct.unpack_from(endian + "Q", data, 32)[0]
e_phentsize, e_phnum = struct.unpack_from(endian + "HH", data, 54)

issues = []
for i in range(e_phnum):
    off = e_phoff + i * e_phentsize
    p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = struct.unpack_from(
        endian + "IIQQQQQQ", data, off
    )
    if p_type == 1 and p_align < 16384:
        issues.append(f"PT_LOAD align={p_align} (<16384)")
    elif p_type == 0x6474e552 and p_align < 16384 and p_memsz > 0:
        issues.append(f"PT_GNU_RELRO align={p_align} (<16384)")

if issues:
    print("FAIL " + "; ".join(issues))
    sys.exit(1)
print("OK 64-bit aligned")
EOF
  ) || {
    echo "FAIL: $label -> $py_out" >&2
    fail=1
    return
  }
  echo "OK: $label ($py_out)"
}

for archive in "$@"; do
  if [[ ! -f "$archive" ]]; then
    echo "FAIL: missing archive $archive" >&2
    fail=1
    continue
  fi

  case "$archive" in
    *.apk)
      if command -v zipalign >/dev/null 2>&1; then
        if zipalign -c -P 16 4 "$archive" >/dev/null; then
          echo "OK: zipalign -P 16 $archive"
        else
          echo "FAIL: zipalign -P 16 failed for $archive" >&2
          fail=1
        fi
      elif [[ -n "${ANDROID_HOME:-}" ]]; then
        zipalign_bin=$(find "$ANDROID_HOME/build-tools" -name zipalign 2>/dev/null | sort -V | tail -n 1 || true)
        if [[ -n "$zipalign_bin" ]]; then
          if "$zipalign_bin" -c -P 16 4 "$archive" >/dev/null; then
            echo "OK: zipalign -P 16 $archive"
          else
            echo "FAIL: zipalign -P 16 failed for $archive" >&2
            fail=1
          fi
        fi
      fi
      ;;
  esac

  extract_dir="$tmpdir/$(basename "$archive").dir"
  mkdir -p "$extract_dir"
  unzip -qq -o "$archive" '*.so' -d "$extract_dir" || true
  while IFS= read -r -d '' so; do
    rel="${so#"$extract_dir"/}"
    case "$rel" in
      *arm64-v8a/*|*x86_64/*)
        check_elf_alignment "$so" "$archive:$rel"
        ;;
    esac
  done < <(find "$extract_dir" -type f -name '*.so' -print0)
done

exit "$fail"
