# Building WellStrand

The [README](README.md) describes the app and how to install it.

## Development

Use Flutter **3.50.4** (Dart **3.14.4**), JDK **17**, and the Android SDK. SQLite 3 build hooks bundle SQLCipher for the app and tests through `hooks.user_defines.sqlite3.source: sqlcipher` in `pubspec.yaml`; no host SQLCipher installation or legacy Flutter SQLCipher plugin is needed. The first test or build downloads a version-matched, SHA-256-verified native binary from the SQLite package's GitHub releases. Linux tests still require the Zstd shared library (`libzstd1` on Ubuntu), which CI installs when missing. iOS builds require macOS, Xcode, and CocoaPods; the minimum supported iOS version is **15.5** for ML Kit OCR. Android is the directly tested platform. Tag releases build Android on Linux. The macOS job that builds unsigned iOS device apps is switched off for now.

```bash
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter run
```

Architecture, implementation plans and benchmark notes are kept locally under `docs/` and are not tracked in Git.

For Android builds with Vulkan GPU acceleration for the on-device LLM (`libggml-vulkan.so`), install `glslc`, `libvulkan-dev`, and `spirv-headers` on Linux (or the Vulkan SDK on macOS/Windows). Without them, CMake defaults to `PHR_LLM_VULKAN=AUTO` and builds CPU-only backends; pass `-DPHR_LLM_VULKAN=ON` to require Vulkan. For optional Qualcomm Hexagon NPU support on `arm64-v8a`, set `HEXAGON_SDK_ROOT` (and `OpenCL_INCLUDE_DIR`/`OpenCL_LIBRARY` for optional Adreno OpenCL).

## Testing on-device AI without an emulator

Run `tool/llm/run-e2e-test.sh` to build the host `libphr_llm` shared library and execute both `grammar_test` and `test/features/parsing/native_llm_pipeline_e2e_test.dart` against a real GGUF model via `dart:ffi`. Pass `--model qwen1.5b --corpus` to test the shipped Qwen 2.5 1.5B catalog model against the digital lab report corpus (automated weekly and on dispatch via `.github/workflows/llm-matrix.yml`), or `--vulkan` to smoke-test Vulkan with Lavapipe fallback (`PHR_LLM_ALLOW_SOFTWARE_VK=1`). On a physical Android phone, use `tool/llm/adb-bench.sh --model qwen1.5b` to cross-compile and run native benchmarks via ADB, or `tool/llm/adb-bench.sh --logcat` to inspect runtime `backend=`, `cachedTokens=`, and timing logs.

After updating Drift or its generator, run `dart run build_runner build` and review the regenerated database code. SQLCipher initialization rejects a runtime without `PRAGMA cipher_version` before applying the vault key; do not replace the hook source with plain SQLite. Tests cover encrypted data at rest, wrong-key rejection, background database isolates and a synthetic SQLCipher 4.5.2 vault fixture. The release workflow retains host SQLCipher setup only when retrying older tags without native-asset configuration.

## Health sync

Open **Health Sync** for the selected profile and enable **Import** or **Export** for each desired metric. Enabling a metric opens the system authorization screen; opening the app alone does not request health access. If access is denied, use **Grant Permissions** to retry or update per-metric access in Health Connect / Apple Health settings.

Android uses Health Connect on Android 9 or newer (install/update Health Connect on older supported Android versions). Core vitals, steps and glucose are supported; Android clinical/medical records are not enabled in this build.

For iPhone deployment, use a signing/provisioning profile with **HealthKit** enabled. Runner includes the HealthKit entitlement and usage descriptions. Apple does not disclose read authorization: denied reads can look like an empty dataset even after the authorization screen has been presented.

## Mobile releases

The [Release Please workflow](.github/workflows/release-please.yml) parses Conventional Commits on `main` and maintains a release PR with grouped release notes, a root `CHANGELOG.md`, and an updated `pubspec.yaml` version. Merging that PR creates a version tag and a draft GitHub release, then directly calls the [mobile release workflow](.github/workflows/release.yml). It validates the tag against `pubspec.yaml` and builds a signed universal APK and AAB using `ccache`. Automated `workflow_call` runs skip re-running formatting, analysis, and unit tests already verified on the PR; manual `v*` tag pushes and `workflow_dispatch` runs still execute them. The iOS build and the Google Play upload are switched off until the WellStrand Play listing exists. Assets and SHA-256 checksums are attached only after the Android build succeeds, and the release is published only after its assets are attached, because the repository uses immutable releases. A failed build leaves the release as a draft, which can be retried through manual dispatch. Workflow artifacts are retained for 14 days.

Manual `v*` tag pushes remain supported. They create a release after the Android build succeeds, if one does not already exist. The F-Droid APK build is triggered manually via `workflow_dispatch` rather than on every tag release. Prerelease tags such as `v1.1.0-rc.1` are marked as prereleases.

### One-time signing setup

Generate a release key locally. The command prompts for passwords; do not put passwords in shell commands or commit the key.

```bash
keytool -genkeypair -v -keystore "$HOME/phr-release.jks" \
  -alias phr -keyalg RSA -keysize 4096 -validity 10000
base64 -w 0 "$HOME/phr-release.jks"
```

Add these repository Actions secrets under **Settings → Secrets and variables → Actions**:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded contents of the keystore |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias (`phr` in the example) |
| `ANDROID_KEY_PASSWORD` | Key password |

Treat the base64 output as a secret. Keep a secure, encrypted off-device backup of the keystore and both passwords: future APK updates must use the same signing key. GitHub cannot return secret values after they are saved. If signing material is generated under `$HOME/.local/share/phr/signing`, back up both `phr-release.jks` and `recovery.json`; the recovery JSON contains plaintext passwords and must remain private. Signing secrets are required; CI never falls back to a debug key. Local release builds without signing environment variables produce unsigned artifacts; normal debug runs are unchanged. The same four signing values can be supplied locally using `ANDROID_KEYSTORE_PATH` instead of `ANDROID_KEYSTORE_BASE64`.

### Release Please setup

Under **Settings → Actions → General → Workflow permissions**, enable **Allow GitHub Actions to create and approve pull requests** (organization policy must also permit it). The workflow grants the built-in `GITHUB_TOKEN` only the repository permissions needed for releases, labels and release PRs; no additional token secret is required.

The [configuration](release-please-config.json) groups features, fixes, performance improvements, reverts, documentation, refactoring, tests, build changes, CI changes and maintenance. The [manifest](.release-please-manifest.json) starts at the existing `1.0.1` release, with its tagged commit as the bootstrap boundary, so older changes are not replayed into the first automated changelog. Tags retain the `v1.2.3` format.

For squash merges, use Conventional Commit PR titles and select **Settings → General → Pull Requests → Allow squash merging → Default commit message → Pull request title**. Preserve breaking-change footers in the final commit body when applicable.

### Create a release

1. Commit changes using `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:` or another configured type, and push them to `main`. `feat:` requests a minor bump, `fix:` requests a patch bump, and `!` or a `BREAKING CHANGE:` footer requests a major bump. Documentation/test/maintenance-only changes appear in the changelog but normally wait for a releasable feature or fix before opening a release PR.
2. Review the generated release PR. The Dart strategy updates the semantic version and increments the integer Android build number after `+` in `pubspec.yaml`; do not bump these manually for the automated path.
3. Merge the release PR when ready. Release Please creates the tag and a draft release with grouped notes, then the mobile jobs build and attach the artifacts without replacing those notes and publish the release.

The built-in `GITHUB_TOKEN` does not trigger a separate workflow run for its tag/release events. The direct reusable-workflow call avoids that limitation for mobile builds. Release Please does not trigger a duplicate `verify-release-pr` run on every push to `main`; approve the `Pull request verification` run on the release PR once when ready to merge (version-only release PRs run only formatting, static analysis, and release script checks).

For a manual release, update `pubspec.yaml` and increment its Android build number, commit and push the changes, then push a matching annotated `v*` tag. The tag must match the version before `+` exactly. Use a new version tag for new code. Re-running a workflow replaces the assets of a draft release, but a published release cannot be changed.

If a workflow-only fix is needed while a tag's release is still a draft or missing, push the fixed workflow to `main`, then use **Actions → Tagged mobile release → Run workflow**, select `main`, enter the existing tag (for example, `v1.0.0`), and choose `target` (`fdroid` for a standalone F-Droid artifact, `android` for Android APK/AAB, or `all` to build and attach both to a draft release). This runs the updated workflow against the original tagged source without moving or replacing the tag. Simply re-running the old failed run uses its original workflow definition and will not apply the fix. For Release Please releases, uploading assets preserves the grouped release body. For manually created releases, the body includes a commit changelist since the previous reachable `v*` tag followed by GitHub-generated pull request/contributor notes. A raw commit `CHANGELOG.md` is attached as an asset in both cases; this is separate from the grouped root changelog maintained by Release Please. The first manual release lists all non-merge commits.

### Install on a phone

Download `WellStrand-v1.0.0.apk` from the repository's **Releases** page, allow APK installation from that browser/file manager in Android settings, and open the APK. The universal APK includes supported Android ABIs. The `.aab` is intended for store distribution and cannot be installed directly. Optionally verify downloaded files against `SHA256SUMS.txt`:

```bash
sha256sum -c SHA256SUMS.txt
```

### iOS artifact

`WellStrand-v1.0.0-ios-unsigned.zip` contains an unsigned device `Runner.app`, not an installable IPA or simulator build. It requires no Apple signing secrets. It cannot be installed directly on an iPhone or uploaded to App Store Connect; use a Mac with Xcode and appropriate Apple signing/provisioning for device deployment. iOS compilation is verified by the macOS CI job, not by local Linux tests.

Releases remain private while the repository is private; testers need repository access. No tag or release is created automatically by local setup.

### F-Droid build

The F-Droid build in `.github/workflows/release.yml` runs only on manual `workflow_dispatch` (`target: fdroid` uploads a standalone `fdroid-release` artifact containing `WellStrand-vX.Y.Z-fdroid.apk` and its `.sha256`; `target: all` also builds Android and attaches both to a draft release). That build has no ML Kit, so it cannot read scanned PDF pages; it compiles PDFium, SQLCipher, and OpenSSL from source with `tool/fdroid/build.sh` inside F-Droid's buildserver image. In GitHub Actions, the job caches prebuilt SQLCipher, PDFium archives, Flutter, Gradle, and `ccache` via `FDROID_REUSE_PREBUILT=1` and `PHR_USE_CCACHE=1`, while `tool/fdroid/build.sh` remains pure from-source by default for F-Droid's servers. F-Droid rebuilds it from the same script and publishes it with the release signature when its build matches byte for byte. `tool/fdroid/tech.softwareologists.phr.yml` is the draft recipe for fdroiddata.

When `pubspec.lock` changes (or OCR/F-Droid/parsing code changes), run `tool/fdroid/update-lock.sh` to regenerate `tool/fdroid/pubspec.lock`; `Flutter verification` checks the lockfile and stripped OCR build when relevant files change.

## Landing site

The landing site's source is in `site/`. `tool/site/build.sh` assembles it with the store screenshots, icon and feature graphic from `fastlane/metadata/android/en-US/images/`, and renders `PRIVACY.md` into `privacy.html` through the GitHub Markdown API. The [Pages workflow](.github/workflows/pages.yml) runs that script and deploys the result to GitHub Pages when a push to `main` changes the site, the images, the privacy policy or the script. It can also be started by hand. Pages must be set to deploy from GitHub Actions under **Settings → Pages → Build and deployment → Source**.

To preview the site locally, run the script with an authenticated `gh` and serve its output:

```bash
tool/site/build.sh /tmp/wellstrand-site
python3 -m http.server -d /tmp/wellstrand-site 8000
```
