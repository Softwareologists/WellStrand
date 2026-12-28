"""Shared helper for running Dart tools (PDFium box extractor, eval harness)."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[3]
EXTRACT_SCRIPT = REPO_ROOT / "tool" / "ml" / "dart" / "extract_pdf_boxes.dart"
DEFAULT_NDK_LLVM_GLOB = "android/sdk/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin"


def build_dart_env(base_env: dict[str, str] | None = None) -> dict[str, str]:
    """Return an env dict with clang on PATH for pdfium_dart native hooks."""
    env = dict(os.environ if base_env is None else base_env)
    if shutil.which("clang", path=env.get("PATH")):
        return env

    candidates: list[Path] = []
    explicit = env.get("ANDROID_NDK_LLVM_BIN")
    if explicit:
        candidates.append(Path(explicit))

    search_roots = [
        Path(env["ANDROID_HOME"]) if env.get("ANDROID_HOME") else None,
        Path(env["ANDROID_SDK_ROOT"]) if env.get("ANDROID_SDK_ROOT") else None,
        Path.home() / "Android" / "Sdk",
    ]
    for root in search_roots:
        if root is None or not root.exists():
            continue
        candidates.extend(
            sorted(root.glob("ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin"), reverse=True)
        )

    for candidate in candidates:
        if (candidate / "clang").exists():
            env["PATH"] = f"{candidate}:{env.get('PATH', '')}"
            break
    return env


def extract_pdf_boxes_batch(pdf_paths: list[Path]) -> dict[Path, dict[str, Any]]:
    """Run app-parity Dart PDFium extraction on a batch of PDFs.

    Returns a mapping from input PDF path to parsed JSON payload (or dict with
    an ``error`` key if that individual PDF failed).
    """
    if not pdf_paths:
        return {}

    env = build_dart_env()
    with tempfile.TemporaryDirectory(prefix="ws_pdfium_batch_") as tmp_dir:
        tmp = Path(tmp_dir)
        manifest: list[dict[str, str]] = []
        out_map: list[tuple[Path, Path]] = []
        for idx, pdf_path in enumerate(pdf_paths):
            resolved = pdf_path.resolve()
            out_path = tmp / f"out_{idx:05d}.json"
            manifest.append({"pdf": str(resolved), "out": str(out_path)})
            out_map.append((pdf_path, out_path))

        manifest_path = tmp / "manifest.json"
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")

        proc = subprocess.run(
            ["dart", "run", str(EXTRACT_SCRIPT), "--batch", str(manifest_path)],
            cwd=str(REPO_ROOT),
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

        results: dict[Path, dict[str, Any]] = {}
        for pdf_path, out_path in out_map:
            if not out_path.exists():
                results[pdf_path] = {
                    "pdf": str(pdf_path),
                    "error": f"No output produced (rc={proc.returncode}): {proc.stderr.strip()}",
                }
                continue
            results[pdf_path] = json.loads(out_path.read_text(encoding="utf-8"))
        return results
