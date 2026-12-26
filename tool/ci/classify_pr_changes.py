#!/usr/bin/env python3
import argparse
import json
import re
import sys
from typing import Any

OUTPUT_KEYS = (
    "run_flutter_setup",
    "run_flutter_analyze",
    "run_flutter_tests",
    "run_fdroid",
    "run_llm",
    "run_android",
    "run_android_apk",
)

# Fail safe before GitHub's 3000-file PR files API limit can truncate changes.
MAX_FILES_BEFORE_FAIL_SAFE = 2999

VERSION_LINE_RE = re.compile(r"^version:\s*[^\s]+$")
APP_VERSION_LINE_RE = re.compile(
    r"^const appVersion = '[^']+'; // x-release-please-version$"
)

FLUTTER_EXACT_FILES = frozenset(
    {
        "pubspec.yaml",
        "pubspec.lock",
        "analysis_options.yaml",
        "l10n.yaml",
        "build.yaml",
    }
)
LLM_EXACT_FILES = frozenset(
    {
        "lib/features/import/domain/metric_match_ai.dart",
        "lib/features/import/domain/report_import_workflow_service.dart",
        "test/features/parsing/native_llm_pipeline_e2e_test.dart",
        "test/support/ffi_local_llm_runtime.dart",
    }
)
ANDROID_APK_EXACT_FILES = frozenset(
    {
        "android/app/build.gradle.kts",
        "android/build.gradle.kts",
        "android/settings.gradle.kts",
        "android/gradle.properties",
        "android/app/proguard-rules.pro",
        "tool/release/check-16kb-alignment.sh",
    }
)
RELEASE_METADATA_FILES = frozenset(
    {
        ".release-please-manifest.json",
        "CHANGELOG.md",
    }
)
CHANGELOG_PREFIX = "fastlane/metadata/android/en-US/changelogs/"


def _all_flags(value: bool) -> dict[str, bool]:
    return {key: value for key in OUTPUT_KEYS}


def _changed_lines(patch: Any) -> list[str] | None:
    if not isinstance(patch, str) or not patch.strip():
        return None
    lines = [
        line[1:]
        for line in patch.splitlines()
        if line.startswith(("+", "-")) and not line.startswith(("+++", "---"))
    ]
    return lines or None


def _matches_only(entry: dict[str, Any], pattern: re.Pattern[str]) -> bool:
    lines = _changed_lines(entry.get("patch"))
    if lines is None:
        return False
    return all(pattern.match(line) for line in lines)


def app_version_only(entry: dict[str, Any]) -> bool:
    return _matches_only(entry, APP_VERSION_LINE_RE)


def pubspec_deps_changed(files: list[dict[str, Any]]) -> bool:
    for entry in files:
        filename = entry["filename"]
        if filename == "pubspec.lock":
            return True
        if filename == "pubspec.yaml" and not _matches_only(entry, VERSION_LINE_RE):
            return True
    return False


def _is_ci_meta(filename: str) -> bool:
    return filename == ".github/workflows/verify.yml" or filename.startswith("tool/ci/")


def _is_release_changelog(filename: str) -> bool:
    if not filename.startswith(CHANGELOG_PREFIX) or not filename.endswith(".txt"):
        return False
    return "/" not in filename[len(CHANGELOG_PREFIX) :]


def _is_release_version_only_pr(
    files: list[dict[str, Any]], deps_changed: bool
) -> bool:
    if deps_changed:
        return False
    for entry in files:
        filename = entry["filename"]
        if filename in RELEASE_METADATA_FILES or _is_release_changelog(filename):
            continue
        if filename == "pubspec.yaml":
            continue
        if filename == "lib/app/app_version.dart" and app_version_only(entry):
            continue
        return False
    return True


def classify_files(files: list[dict[str, Any]]) -> dict[str, bool]:
    if not files or len(files) >= MAX_FILES_BEFORE_FAIL_SAFE:
        return _all_flags(True)

    for entry in files:
        if not isinstance(entry, dict) or not isinstance(entry.get("filename"), str):
            return _all_flags(True)

    filenames = [entry["filename"] for entry in files]
    if any(_is_ci_meta(name) for name in filenames):
        return _all_flags(True)

    deps_changed = pubspec_deps_changed(files)
    if _is_release_version_only_pr(files, deps_changed):
        analyze = any(
            name in ("lib/app/app_version.dart", "pubspec.yaml") for name in filenames
        )
        return {
            "run_flutter_setup": analyze,
            "run_flutter_analyze": analyze,
            "run_flutter_tests": False,
            "run_fdroid": False,
            "run_llm": False,
            "run_android": False,
            "run_android_apk": False,
        }

    run_flutter_analyze = any(
        name.startswith(("lib/", "test/", "tool/fdroid/", "assets/"))
        or name.endswith(".dart")
        or name in FLUTTER_EXACT_FILES
        for name in filenames
    )
    run_flutter_tests = run_flutter_analyze
    run_fdroid = deps_changed or any(
        entry["filename"].startswith(
            ("tool/fdroid/", "lib/features/parsing/", "lib/features/import/", "assets/licenses/")
        )
        or (
            entry["filename"].startswith("lib/app/")
            and not (
                entry["filename"] == "lib/app/app_version.dart"
                and app_version_only(entry)
            )
        )
        for entry in files
    )
    run_flutter_setup = run_flutter_analyze or run_flutter_tests or run_fdroid
    run_llm = any(
        name.startswith(("native/llm/", "third_party/", "lib/features/parsing/", "tool/llm/"))
        or name in LLM_EXACT_FILES
        for name in filenames
    )
    run_android = deps_changed or any(
        name.startswith(("android/", "native/", "third_party/"))
        or name == "tool/release/check-16kb-alignment.sh"
        for name in filenames
    )
    run_android_apk = deps_changed or any(
        name.startswith(
            ("native/", "third_party/", "android/app/src/main/cpp/", "android/gradle/wrapper/")
        )
        or name in ANDROID_APK_EXACT_FILES
        for name in filenames
    )

    return {
        "run_flutter_setup": run_flutter_setup,
        "run_flutter_analyze": run_flutter_analyze,
        "run_flutter_tests": run_flutter_tests,
        "run_fdroid": run_fdroid,
        "run_llm": run_llm,
        "run_android": run_android,
        "run_android_apk": run_android_apk,
    }


def parse_ndjson(raw: str) -> tuple[list[dict[str, Any]], bool]:
    files: list[dict[str, Any]] = []
    for line in raw.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        try:
            item = json.loads(stripped)
        except json.JSONDecodeError:
            return [], False
        if not isinstance(item, dict) or not isinstance(item.get("filename"), str):
            return [], False
        files.append(item)
    return files, True


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Classify PR changed files (NDJSON) into CI job flags."
    )
    parser.add_argument(
        "input_file",
        nargs="?",
        help="Optional path to NDJSON input file (defaults to stdin).",
    )
    parser.add_argument(
        "--github-output",
        help="Optional path to append key=true|false GitHub Actions outputs.",
    )
    args = parser.parse_args(argv)

    if args.input_file:
        with open(args.input_file, encoding="utf-8") as handle:
            raw = handle.read()
    else:
        raw = sys.stdin.read()

    files, valid = parse_ndjson(raw)
    if not valid or not files:
        flags = _all_flags(True)
        reason = "invalid JSON input" if not valid else "empty file list"
        print(f"Fail-safe enabled ({reason}): running all checks.")
    else:
        flags = classify_files(files)
        print(f"Classified {len(files)} changed file(s):")
        for entry in files[:25]:
            print(f"  - {entry['filename']}")
        if len(files) > 25:
            print(f"  ... ({len(files) - 25} more)")

    for key in OUTPUT_KEYS:
        print(f"{key}={'true' if flags[key] else 'false'}")

    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as handle:
            for key in OUTPUT_KEYS:
                handle.write(f"{key}={'true' if flags[key] else 'false'}\n")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
