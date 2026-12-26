import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import classify_pr_changes as classifier  # noqa: E402

SCRIPT_PATH = Path(__file__).resolve().parent / "classify_pr_changes.py"

VERSION_PATCH = "@@ -1,7 +1,7 @@\n-version: 2.2.0+13\n+version: 2.2.1+14\n"
APP_VERSION_PATCH = (
    "@@ -1,4 +1,4 @@\n"
    "-const appVersion = '2.2.0'; // x-release-please-version\n"
    "+const appVersion = '2.2.1'; // x-release-please-version\n"
)


def make_flags(**overrides: bool) -> dict[str, bool]:
    flags = {key: False for key in classifier.OUTPUT_KEYS}
    flags.update(overrides)
    return flags


class ClassifyPrChangesTest(unittest.TestCase):
    def test_docs_site_and_fastlane_only_skip_all_jobs(self) -> None:
        files = [
            {"filename": "README.md", "patch": "+hello"},
            {"filename": "site/index.html", "patch": "+<p>hi</p>"},
            {"filename": "fastlane/metadata/android/en-US/short_description.txt", "patch": "+desc"},
        ]
        self.assertEqual(classifier.classify_files(files), make_flags())

    def test_non_verify_workflow_change_skips_all_jobs(self) -> None:
        files = [
            {"filename": ".github/workflows/pages.yml", "patch": "@@ -1 +1 @@\n-a\n+b"},
        ]
        self.assertEqual(classifier.classify_files(files), make_flags())

    def test_release_please_version_only_pr_runs_only_analyze(self) -> None:
        files = [
            {"filename": ".release-please-manifest.json", "patch": '-".": "2.2.0"\n+".": "2.2.1"'},
            {"filename": "CHANGELOG.md", "patch": "+## 2.2.1"},
            {"filename": "pubspec.yaml", "patch": VERSION_PATCH},
            {"filename": "lib/app/app_version.dart", "patch": APP_VERSION_PATCH},
        ]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(run_flutter_setup=True, run_flutter_analyze=True),
        )

    def test_release_metadata_with_changelog_only_skips_flutter_setup(self) -> None:
        files = [
            {"filename": "CHANGELOG.md", "patch": "+entry"},
            {"filename": "fastlane/metadata/android/en-US/changelogs/15.txt", "patch": "+notes"},
        ]
        self.assertEqual(classifier.classify_files(files), make_flags())

    def test_pubspec_dependency_change_triggers_tests_fdroid_and_android_apk(self) -> None:
        dep_patch = "@@ -10,6 +10,7 @@\n-  http: ^1.2.2\n+  http: ^1.3.0\n"
        files = [{"filename": "pubspec.yaml", "patch": dep_patch}]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(
                run_flutter_setup=True,
                run_flutter_analyze=True,
                run_flutter_tests=True,
                run_fdroid=True,
                run_android=True,
                run_android_apk=True,
            ),
        )

    def test_pubspec_missing_patch_fails_safe_as_dep_change(self) -> None:
        files = [{"filename": "pubspec.yaml", "patch": None}]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(
                run_flutter_setup=True,
                run_flutter_analyze=True,
                run_flutter_tests=True,
                run_fdroid=True,
                run_android=True,
                run_android_apk=True,
            ),
        )

    def test_pubspec_lock_change_triggers_tests_fdroid_and_android_apk(self) -> None:
        files = [{"filename": "pubspec.lock", "patch": None}]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(
                run_flutter_setup=True,
                run_flutter_analyze=True,
                run_flutter_tests=True,
                run_fdroid=True,
                run_android=True,
                run_android_apk=True,
            ),
        )

    def test_app_version_non_version_edit_triggers_tests_and_fdroid(self) -> None:
        files = [
            {"filename": "lib/app/app_version.dart", "patch": "+const extra = 1;\n"},
        ]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(
                run_flutter_setup=True,
                run_flutter_analyze=True,
                run_flutter_tests=True,
                run_fdroid=True,
            ),
        )

    def test_pure_dart_ui_feature_pr_skips_heavy_jobs(self) -> None:
        files = [
            {"filename": "lib/features/trends/presentation/trends_screen.dart", "patch": "+//"},
            {"filename": "test/features/trends/trends_flow_test.dart", "patch": "+//"},
        ]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(
                run_flutter_setup=True,
                run_flutter_analyze=True,
                run_flutter_tests=True,
            ),
        )

    def test_parsing_dart_pr_runs_tests_fdroid_and_llm_only(self) -> None:
        files = [
            {"filename": "lib/features/parsing/domain/llm_extraction_json_parser.dart", "patch": "+x"},
        ]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(
                run_flutter_setup=True,
                run_flutter_analyze=True,
                run_flutter_tests=True,
                run_fdroid=True,
                run_llm=True,
            ),
        )

    def test_android_kotlin_only_skips_apk_and_llm(self) -> None:
        files = [
            {
                "filename": "android/app/src/main/kotlin/tech/softwareologists/phr/MainActivity.kt",
                "patch": "+x",
            },
        ]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(run_android=True),
        )

    def test_android_gradle_change_runs_android_and_apk(self) -> None:
        files = [{"filename": "android/app/build.gradle.kts", "patch": "+x"}]
        self.assertEqual(
            classifier.classify_files(files),
            make_flags(run_android=True, run_android_apk=True),
        )

    def test_native_llm_change_runs_llm_android_and_apk(self) -> None:
        for path in ("native/llm/src/phr_llm.cpp", "third_party/llama.cpp"):
            with self.subTest(path=path):
                self.assertEqual(
                    classifier.classify_files([{"filename": path, "patch": "+x"}]),
                    make_flags(run_llm=True, run_android=True, run_android_apk=True),
                )

    def test_ci_meta_paths_run_all_jobs(self) -> None:
        for path in (".github/workflows/verify.yml", "tool/ci/classify_pr_changes.py"):
            with self.subTest(path=path):
                self.assertEqual(
                    classifier.classify_files([{"filename": path, "patch": "+x"}]),
                    make_flags(**{k: True for k in classifier.OUTPUT_KEYS}),
                )

    def test_cli_github_output_and_fail_safe_modes(self) -> None:
        all_true = {k: "true" for k in classifier.OUTPUT_KEYS}
        cases = {
            "empty": "",
            "malformed_json": "{not-json\n",
            "too_many_files": "\n".join(
                json.dumps({"filename": f"docs/file_{i}.md", "patch": "+x"})
                for i in range(2999)
            ),
        }
        for label, payload in cases.items():
            with self.subTest(case=label):
                with tempfile.NamedTemporaryFile(mode="r+", encoding="utf-8") as out:
                    proc = subprocess.run(
                        [sys.executable, str(SCRIPT_PATH), "--github-output", out.name],
                        input=payload,
                        text=True,
                        capture_output=True,
                        check=True,
                    )
                    self.assertIn("run_flutter_setup=true", proc.stdout)
                    out.seek(0)
                    parsed = dict(
                        line.strip().split("=", 1) for line in out if line.strip()
                    )
                    self.assertEqual(parsed, all_true)

    def test_cli_writes_exact_release_pr_outputs(self) -> None:
        payload = "\n".join(
            [
                json.dumps({"filename": "pubspec.yaml", "patch": VERSION_PATCH}),
                json.dumps({"filename": "lib/app/app_version.dart", "patch": APP_VERSION_PATCH}),
                json.dumps({"filename": "CHANGELOG.md", "patch": "+## 2.2.1"}),
            ]
        )
        with tempfile.NamedTemporaryFile(mode="r+", encoding="utf-8") as out:
            subprocess.run(
                [sys.executable, str(SCRIPT_PATH), "--github-output", out.name],
                input=payload,
                text=True,
                capture_output=True,
                check=True,
            )
            out.seek(0)
            parsed = dict(line.strip().split("=", 1) for line in out if line.strip())
        self.assertEqual(
            parsed,
            {
                "run_flutter_setup": "true",
                "run_flutter_analyze": "true",
                "run_flutter_tests": "false",
                "run_fdroid": "false",
                "run_llm": "false",
                "run_android": "false",
                "run_android_apk": "false",
            },
        )


if __name__ == "__main__":
    unittest.main()
