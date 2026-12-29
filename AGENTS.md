# Agent Instructions for WellStrand

Before writing or modifying code:
1. Follow the feature-first Clean Architecture boundaries (`domain/` pure Dart; `presentation/` never imports `data/`; cross-feature imports only via `domain/` or `core/`).
2. Keep comments minimal: never write comments explaining *what* code does. Only document non-obvious *why* when code cannot express it.
3. Write behavioral tests covering real contracts and failure modes across real collaborators; stub only external I/O boundaries.
4. Before concluding any task, run `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, and `flutter test`, and commit verified changes using Conventional Commit prefixes (`feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`). Submit changes to protected `main` through a pull request from a feature branch; do not push directly to `main`. Merging requires one approval, resolved review conversations, an up-to-date branch, and the `Flutter verification` check. On Linux hosts without system `clang`, prepend the Android NDK LLVM `bin` directory (e.g. `$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin`) to `PATH` when running `flutter test` so `pdfium_dart`'s native asset hook finds `clang`.
