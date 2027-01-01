# Changelog

## [2.5.1](https://github.com/Softwareologists/WellStrand/compare/v2.5.0...v2.5.1) (2027-01-01)


### Bug Fixes

* **ci:** build the minimal ONNX Runtime AAR for all ABIs in release ([37ea6eb](https://github.com/Softwareologists/WellStrand/commit/37ea6ebd36846160c81d245715822141ed382b07))

## [2.5.0](https://github.com/Softwareologists/WellStrand/compare/v2.4.0...v2.5.0) (2027-01-01)


### Features

* allow editing imported reports and fix micro unit parsing ([#85](https://github.com/Softwareologists/WellStrand/issues/85)) ([bd1b05e](https://github.com/Softwareologists/WellStrand/commit/bd1b05e7e669b94fffbe5ca9b284715fd34b41e6))
* deterministic 4-stage Reiter & Dale NLG pipeline (Python blueprint + pure Dart port) ([#88](https://github.com/Softwareologists/WellStrand/issues/88)) ([2f1fafb](https://github.com/Softwareologists/WellStrand/commit/2f1fafb5a1dcd8a371321d4fd90631cba46fc1ad))
* **explanations,normalization:** centralize clinical metadata, typed NLG pipeline, l10n parity, and E2E test consolidation ([#90](https://github.com/Softwareologists/WellStrand/issues/90)) ([55f6eed](https://github.com/Softwareologists/WellStrand/commit/55f6eed148fe25e79385cc5c88f398f237eef505))
* **ml:** add local narrative D2T bake-off pipeline and clinical safety rules ([#87](https://github.com/Softwareologists/WellStrand/issues/87)) ([49f6a08](https://github.com/Softwareologists/WellStrand/commit/49f6a084081d8e00ad8def60ed50fadbd336b941))


### Bug Fixes

* **health-sync,trends:** make health backfill configurable from earliest report and improve overlay chart ([#86](https://github.com/Softwareologists/WellStrand/issues/86)) ([675f1cf](https://github.com/Softwareologists/WellStrand/commit/675f1cf3d66444f458b213ae3fed53c000a45dde))
* **import:** preserve scroll position when returning from check page ([#83](https://github.com/Softwareologists/WellStrand/issues/83)) ([033a25a](https://github.com/Softwareologists/WellStrand/commit/033a25a28ca710e5dddaff0e18a881b5ccb95cb2))


### Performance Improvements

* reduce Android app size (A1-A4 optimizations) ([#82](https://github.com/Softwareologists/WellStrand/issues/82)) ([b564b1b](https://github.com/Softwareologists/WellStrand/commit/b564b1bbf6962dc7ab57b1e447bf20b4664da4cd))


### Documentation

* add Android version code 17 release notes ([#91](https://github.com/Softwareologists/WellStrand/issues/91)) ([f2f90c9](https://github.com/Softwareologists/WellStrand/commit/f2f90c9d558a2db7c9dbdb51e2414482ba07ce00))
* add Apache 2.0 NOTICE file and GitHub templates ([#89](https://github.com/Softwareologists/WellStrand/issues/89)) ([ee1f57e](https://github.com/Softwareologists/WellStrand/commit/ee1f57e3daf7ad64c37eb110f32e6dd0e4761f59))

## [2.4.0](https://github.com/Softwareologists/WellStrand/compare/v2.3.0...v2.4.0) (2026-12-29)


### Features

* set up app localization and extract all user-facing strings to ARB ([#78](https://github.com/Softwareologists/WellStrand/issues/78)) ([1c3d038](https://github.com/Softwareologists/WellStrand/commit/1c3d038fbe35ffdfe485da805d1b01b78ffc9cde))


### Bug Fixes

* keep ONNX Runtime classes in Android release ProGuard rules ([#79](https://github.com/Softwareologists/WellStrand/issues/79)) ([af22ab2](https://github.com/Softwareologists/WellStrand/commit/af22ab21f1313699b6f091d51c637a7662736a1e))


### Documentation

* add Android version code 16 release notes ([#81](https://github.com/Softwareologists/WellStrand/issues/81)) ([be346e8](https://github.com/Softwareologists/WellStrand/commit/be346e85dcc46cf1f16f4c593cf46c8a666dccb9))

## [2.3.0](https://github.com/Softwareologists/WellStrand/compare/v2.2.1...v2.3.0) (2026-12-29)


### Features

* **import,parsing:** wire hybrid ML bundle, calibrated accept gate, and phr.ml logs ([#68](https://github.com/Softwareologists/WellStrand/issues/68)) ([3ac92b4](https://github.com/Softwareologists/WellStrand/commit/3ac92b476d628ed4b5ae8a69ae132ae69669b4d9))
* **ml,parsing:** hybrid lab-report extraction, LOINC matching, and build-time ONNX bundle ([#67](https://github.com/Softwareologists/WellStrand/issues/67)) ([ff383a4](https://github.com/Softwareologists/WellStrand/commit/ff383a47853ffe96389c36ba335996db99f39166))
* **parsing,import:** select demographic reference ranges from active profile ([#70](https://github.com/Softwareologists/WellStrand/issues/70)) ([12f640a](https://github.com/Softwareologists/WellStrand/commit/12f640a283c80b45d0b3fa0c376b9d8b0c7eec3b))
* persist in-progress PDF import review across app restarts ([#71](https://github.com/Softwareologists/WellStrand/issues/71)) ([d966dc0](https://github.com/Softwareologists/WellStrand/commit/d966dc0f8d189200f43a0779044af75c71476ebc))


### Bug Fixes

* keep PDF import spinner smooth during extraction ([#73](https://github.com/Softwareologists/WellStrand/issues/73)) ([3fe8eb0](https://github.com/Softwareologists/WellStrand/commit/3fe8eb042da2598f0b45cbb9e6cb95479a1e918d))
* **llm:** skip Vulkan backend on pre-1.2 GPUs and use c++_shared STL ([#65](https://github.com/Softwareologists/WellStrand/issues/65)) ([0f08793](https://github.com/Softwareologists/WellStrand/commit/0f087933df46ba231a553ea536ce1de51e179e76))
* **parsing:** parse and normalize multiplication-format lab units ([#76](https://github.com/Softwareologists/WellStrand/issues/76)) ([29a8b8b](https://github.com/Softwareologists/WellStrand/commit/29a8b8b144b105d4fedcfb00f2e914032f41b30f))
* **parsing:** restore LOINC alias fast path, query expansion, and section isolation ([#75](https://github.com/Softwareologists/WellStrand/issues/75)) ([78a9941](https://github.com/Softwareologists/WellStrand/commit/78a9941f0ddb7ed16070b84cfa688b80d97bed28))
* polish UI cosmetic issues, duplicate badges, and pluralization ([#74](https://github.com/Softwareologists/WellStrand/issues/74)) ([739c3a0](https://github.com/Softwareologists/WellStrand/commit/739c3a096841eebecd92cd212d9df65a780a013e))
* remove decorative dot from LatestReportCard empty state ([#72](https://github.com/Softwareologists/WellStrand/issues/72)) ([608902d](https://github.com/Softwareologists/WellStrand/commit/608902dd960a70470d08f138e716a1e61e67a9e6))


### Documentation

* add Android version code 15 release notes ([#77](https://github.com/Softwareologists/WellStrand/issues/77)) ([29c8c84](https://github.com/Softwareologists/WellStrand/commit/29c8c84d6b5caa71e48098d53a10b9210e56942f))


### Refactoring

* remove LLM runtime, BYOK, model downloads, and internet permission ([#69](https://github.com/Softwareologists/WellStrand/issues/69)) ([5468448](https://github.com/Softwareologists/WellStrand/commit/54684488710007fa9b555c34bc938d0c5a52a4ed))


### Continuous Integration

* cut pipeline compute minutes with path filtering, ccache, and ABI fixes ([#63](https://github.com/Softwareologists/WellStrand/issues/63)) ([424fa85](https://github.com/Softwareologists/WellStrand/commit/424fa8534d3da6e7cd59173c8cecd9e9173bb6d7))

## [2.2.1](https://github.com/Softwareologists/WellStrand/compare/v2.2.0...v2.2.1) (2026-12-26)


### Performance Improvements

* **llm:** accelerate on-device inference and add emulator-free AI test suite ([#61](https://github.com/Softwareologists/WellStrand/issues/61)) ([e0e49f8](https://github.com/Softwareologists/WellStrand/commit/e0e49f8b8ec990bc06121469ab7ff3e778be0417))

## [2.2.0](https://github.com/Softwareologists/WellStrand/compare/v2.1.0...v2.2.0) (2026-12-25)


### Features

* adopt Material 3 Expressive and Google Developer Guidelines (P0–P3) ([#55](https://github.com/Softwareologists/WellStrand/issues/55)) ([f4f3634](https://github.com/Softwareologists/WellStrand/commit/f4f363487c73695ae65232e2dbcf4c91eb43e816))
* **health-sync:** add select-all import and export toggles ([#60](https://github.com/Softwareologists/WellStrand/issues/60)) ([81c6587](https://github.com/Softwareologists/WellStrand/commit/81c658782544b447be64907d8138d242fbee7ecb))
* redesign UI with Tonal Strand Material 3 Expressive theme ([#54](https://github.com/Softwareologists/WellStrand/issues/54)) ([ae1c9ae](https://github.com/Softwareologists/WellStrand/commit/ae1c9ae0bfde9623d397024f33d34c9ef30ffb6a))


### Bug Fixes

* compile against Android 37.2, migrate biometric 1.4, and update dependencies ([#57](https://github.com/Softwareologists/WellStrand/issues/57)) ([015b327](https://github.com/Softwareologists/WellStrand/commit/015b327f56385cc765a14c85b1470e7fd82d8076))
* keep background AI import alive and handle real multi-page reports ([#52](https://github.com/Softwareologists/WellStrand/issues/52)) ([1eea31b](https://github.com/Softwareologists/WellStrand/commit/1eea31b0c7cb3b4daa32b4d9cb851dfeb7774839))
* resolve Android edge-to-edge inset offsets, system bar contrast, and foldable posture gaps ([#59](https://github.com/Softwareologists/WellStrand/issues/59)) ([39a492e](https://github.com/Softwareologists/WellStrand/commit/39a492eede75ddedeccee55e1e355f661abf0e64))


### Documentation

* add Android version code 13 release notes ([#56](https://github.com/Softwareologists/WellStrand/issues/56)) ([7406854](https://github.com/Softwareologists/WellStrand/commit/740685465bbe25079d517c20042e23931418a606))


### Maintenance

* **main:** release 2.2.0 ([#53](https://github.com/Softwareologists/WellStrand/issues/53)) ([a8dc222](https://github.com/Softwareologists/WellStrand/commit/a8dc222ce70985c284b0cd67b31453fe7a107fef))

## [2.1.0](https://github.com/Softwareologists/WellStrand/compare/v2.0.0...v2.1.0) (2026-12-22)


### Features

* process PDF AI imports in background with live preview and notifications ([#48](https://github.com/Softwareologists/WellStrand/issues/48)) ([2fe70b5](https://github.com/Softwareologists/WellStrand/commit/2fe70b5aa09dc4b6bd8b04808292aa78d12b84de))


### Bug Fixes

* base AI model RAM suggestions on total RAM minus system usage ([#50](https://github.com/Softwareologists/WellStrand/issues/50)) ([85d9a4d](https://github.com/Softwareologists/WellStrand/commit/85d9a4db87fb94bde48dbde37a4c39475e008923))


### Maintenance

* **deps:** bump actions/setup-java from 5 to 6 ([#46](https://github.com/Softwareologists/WellStrand/issues/46)) ([582f98a](https://github.com/Softwareologists/WellStrand/commit/582f98a59128306a3998aca15f3304c25f304e97))
* **deps:** bump androidx.work:work-runtime-ktx from 2.11.2 to 2.12.0 in /android in the android-compatible-updates group ([#45](https://github.com/Softwareologists/WellStrand/issues/45)) ([dc1c517](https://github.com/Softwareologists/WellStrand/commit/dc1c517e8263f84e0ea921d6ad0a0a75dc5aff2e))
* **deps:** bump the flutter-compatible-updates group with 3 updates ([#47](https://github.com/Softwareologists/WellStrand/issues/47)) ([92b9e9f](https://github.com/Softwareologists/WellStrand/commit/92b9e9f3c5d8e25be2dd945ecb34672c618e64ba))

## [2.0.0](https://github.com/Softwareologists/WellStrand/compare/v1.5.0...v2.0.0) (2026-12-18)


### ⚠ BREAKING CHANGES

* rename the app to WellStrand ([#42](https://github.com/Softwareologists/WellStrand/issues/42))

### Features

* rename the app to WellStrand ([#42](https://github.com/Softwareologists/WellStrand/issues/42)) ([95ff174](https://github.com/Softwareologists/WellStrand/commit/95ff17428844a38ec1c68e77fbc06f313f22f3fb))


### Documentation

* split the README, add a landing site and a privacy page ([#44](https://github.com/Softwareologists/WellStrand/issues/44)) ([1579dcb](https://github.com/Softwareologists/WellStrand/commit/1579dcb796ffba5798d810fb3e709331bfda4979))

## [1.5.0](https://github.com/Softwareologists/VitArca/compare/v1.4.1...v1.5.0) (2026-12-18)


### Features

* on-device AI for lab reports, visit prep, Health Connect context and report deletion ([#37](https://github.com/Softwareologists/VitArca/issues/37)) ([83e9811](https://github.com/Softwareologists/VitArca/commit/83e981159adbb0fc8f4a14212af2c6c37df522fa))


### Bug Fixes

* guard the Android 10 biometric check and add the version code 10 release notes ([#38](https://github.com/Softwareologists/VitArca/issues/38)) ([9b6a88b](https://github.com/Softwareologists/VitArca/commit/9b6a88be041a014f68f67c6400677daa11dad9a6))
* **health-sync:** name types in the consent dialog and turn refused toggles off ([#39](https://github.com/Softwareologists/VitArca/issues/39)) ([576cebd](https://github.com/Softwareologists/VitArca/commit/576cebd58dfd3679f11e0b1a075ca8242c930cd7))
* **import:** read ranges printed under a result, remember entered ranges per lab, and skip page headers and non-results ([#41](https://github.com/Softwareologists/VitArca/issues/41)) ([c6b05a8](https://github.com/Softwareologists/VitArca/commit/c6b05a88946e0b3d62c1ea65ac778a30ce7d5b81))
* review feedback on import, device backup and AI-ordered match suggestions ([#40](https://github.com/Softwareologists/VitArca/issues/40)) ([3442cfc](https://github.com/Softwareologists/VitArca/commit/3442cfcf5fe67e619695d87714f24320cc1eec7a))


### Continuous Integration

* **release:** upload each release bundle to Google Play closed testing ([#35](https://github.com/Softwareologists/VitArca/issues/35)) ([cfcc0f1](https://github.com/Softwareologists/VitArca/commit/cfcc0f14935325da8531d2a3fc28b31587842d2a))

## [1.4.1](https://github.com/Softwareologists/VitArca/compare/v1.4.0...v1.4.1) (2026-12-17)


### Maintenance

* **fdroid:** point the recipe at v1.4.0 and pin the signing key ([#31](https://github.com/Softwareologists/VitArca/issues/31)) ([cd70006](https://github.com/Softwareologists/VitArca/commit/cd7000622f7f9eafa1780fc267e162b7f9c4bbc0))

## [1.4.0](https://github.com/Softwareologists/VitArca/compare/v1.3.1...v1.4.0) (2026-12-16)


### Features

* **import:** approve flagged results and check them against the sour… ([#28](https://github.com/Softwareologists/VitArca/issues/28)) ([2fb61b8](https://github.com/Softwareologists/VitArca/commit/2fb61b8f2ecccba3ae056caf42b21527b92dbb32))


### Bug Fixes

* **fdroid:** install C headers and add the F-Droid listing ([#27](https://github.com/Softwareologists/VitArca/issues/27)) ([2488d81](https://github.com/Softwareologists/VitArca/commit/2488d81393532f868669f00625503e5bf0cd9c05))

## [1.3.1](https://github.com/Softwareologists/VitArca/compare/v1.3.0...v1.3.1) (2026-12-16)


### Bug Fixes

* **fdroid:** bootstrap Flutter before reading its version ([#25](https://github.com/Softwareologists/VitArca/issues/25)) ([db8b7ed](https://github.com/Softwareologists/VitArca/commit/db8b7ed3d53b50c5e7b88abd25e80acf91a01e15))

## [1.3.0](https://github.com/Softwareologists/VitArca/compare/v1.2.0...v1.3.0) (2026-12-16)


### Features

* **android:** add an F-Droid build without ML Kit OCR ([34a5a40](https://github.com/Softwareologists/VitArca/commit/34a5a404e3f2d3c27572c01d454c249892e954e9))
* **android:** add an F-Droid build without ML Kit OCR ([53d2758](https://github.com/Softwareologists/VitArca/commit/53d2758427c198530b75d063c27aa1691986f749))


### Bug Fixes

* **ci:** prevent PR verification cache poisoning ([76ab2f5](https://github.com/Softwareologists/VitArca/commit/76ab2f59a1b11061ffa7260334c07452e1dce0a7))
* **ci:** prevent PR verification cache poisoning ([af508ae](https://github.com/Softwareologists/VitArca/commit/af508ae0573c7f407a29665987acdce7b486ab66))
* **ios:** re-enable Swift Package Manager ([c4b34dc](https://github.com/Softwareologists/VitArca/commit/c4b34dc6b7639a6bdec6230b5ebe6e3db2899e12))
* **ios:** re-enable Swift Package Manager ([d3f29b7](https://github.com/Softwareologists/VitArca/commit/d3f29b770b027a2d1cfa3b1dc4fcbb3176a7a12a))
* migrate SQLCipher to SQLite 3 native assets ([dad1261](https://github.com/Softwareologists/VitArca/commit/dad126154bfe82de874c4bc5104dac5f0da9f05c))
* **release:** publish releases only after their assets are attached ([#23](https://github.com/Softwareologists/VitArca/issues/23)) ([87e884d](https://github.com/Softwareologists/VitArca/commit/87e884d55b942ef07fca9680d9905237c065b255))
* use CocoaPods for unsupported iOS plugins ([c18ab38](https://github.com/Softwareologists/VitArca/commit/c18ab3820b869ec8630518c189a172fd2a8c1ccb))


### Documentation

* preserve existing README content ([febc7c7](https://github.com/Softwareologists/VitArca/commit/febc7c733c4416af44591c34ae7463fb9ce8fd70))
* record protected main verification setup ([cb49085](https://github.com/Softwareologists/VitArca/commit/cb490859c617a3925ff16c2047d62f4875634e26))


### Continuous Integration

* stop release PR verification runs cancelling each other ([#21](https://github.com/Softwareologists/VitArca/issues/21)) ([c7d7b0c](https://github.com/Softwareologists/VitArca/commit/c7d7b0c3b6b29b61120a7377a937441ad9402430))


### Maintenance

* automate conventional commit releases with release please ([29e6baa](https://github.com/Softwareologists/VitArca/commit/29e6baa0d1d10d2b69f8373c8523015f3eac3213))
* cache Android release toolchains and native test dependencies ([1c8a623](https://github.com/Softwareologists/VitArca/commit/1c8a623d93be3d964b38d93ab1cba0f70d3b177c))
* **deps:** bump actions/cache from 5 to 6 ([3106c04](https://github.com/Softwareologists/VitArca/commit/3106c0462fb4d475729be52d9a5aca570f4ad17b))
* **deps:** bump actions/cache from 5 to 6 ([55d183c](https://github.com/Softwareologists/VitArca/commit/55d183c244eda761a4803b4c2639e3c149c8e9db))
* **deps:** bump actions/checkout from 4 to 7 ([c3e3fb3](https://github.com/Softwareologists/VitArca/commit/c3e3fb3817db56595d3a81750368a38b5f47f3a6))
* **deps:** bump actions/checkout from 4 to 7 ([12b74bb](https://github.com/Softwareologists/VitArca/commit/12b74bb481ddd4844d401f94e50aa534213b52eb))
* **deps:** bump actions/download-artifact from 4 to 8 ([9f64dcf](https://github.com/Softwareologists/VitArca/commit/9f64dcfd2d8620c16ba18d76d2f4fef2943701d6))
* **deps:** bump actions/download-artifact from 4 to 8 ([53bfbb9](https://github.com/Softwareologists/VitArca/commit/53bfbb99cdac072cb8cbf25fbb04034265c8928d))
* **deps:** bump actions/upload-artifact from 4 to 7 ([20c3001](https://github.com/Softwareologists/VitArca/commit/20c3001c645950c6b1710920c4e0944d210ee84f))
* **deps:** bump actions/upload-artifact from 4 to 7 ([e5d9ee0](https://github.com/Softwareologists/VitArca/commit/e5d9ee033276616bfde28d027924be65aaa96ed7))
* **deps:** bump android-actions/setup-android from 3 to 4 ([8509f67](https://github.com/Softwareologists/VitArca/commit/8509f678de68f7df66420463e2b4a4ec9d8cbdaf))
* **deps:** bump android-actions/setup-android from 3 to 4 ([a45cbef](https://github.com/Softwareologists/VitArca/commit/a45cbef9f9ef18060fb22b6401b10ad9c4c85971))
* **deps:** bump cupertino_icons from 1.0.9 to 2.0.0 ([6358c95](https://github.com/Softwareologists/VitArca/commit/6358c956944d901563259267250b0a2494f2250e))
* **deps:** bump cupertino_icons from 1.0.9 to 2.0.0 ([b7977d8](https://github.com/Softwareologists/VitArca/commit/b7977d8a796cd36c2417189636c0a9d0f7ffa17f))
* **deps:** bump equatable from 2.1.0 to 3.0.0 ([4b34a87](https://github.com/Softwareologists/VitArca/commit/4b34a872844005d16cafd478960cbe76fb929dee))
* **deps:** bump equatable from 2.1.0 to 3.0.0 ([bcd25f2](https://github.com/Softwareologists/VitArca/commit/bcd25f2f15211297c49725c6f5c241e5c637a910))
* **deps:** bump google_mlkit_text_recognition from 0.15.1 to 1.0.3 ([771ad08](https://github.com/Softwareologists/VitArca/commit/771ad08fa64b7f248921d9bc96a5a72c265fc69d))
* **deps:** bump google_mlkit_text_recognition from 0.15.1 to 1.0.3 ([fccd864](https://github.com/Softwareologists/VitArca/commit/fccd8640c62d6bbd73512506308e2bb5ef387024))
* **deps:** bump pdfrx from 2.6.6 to 3.7.0 ([50bcd7a](https://github.com/Softwareologists/VitArca/commit/50bcd7a016cc8f17cbea05956113a9ab066346fe))
* **deps:** bump pdfrx from 2.6.6 to 3.7.0 ([ed4e1be](https://github.com/Softwareologists/VitArca/commit/ed4e1be4145a033837bd49bfd08ffd639af85ebd))
* **deps:** bump the android-compatible-updates group ([f621914](https://github.com/Softwareologists/VitArca/commit/f62191433b1911cb42907c5c87581447b1149c4d))
* **deps:** bump the android-compatible-updates group in /android with 4 updates ([e5a3243](https://github.com/Softwareologists/VitArca/commit/e5a32437f84c0e53b3317f10f55a585e29d45f28))
* **deps:** bump the flutter-compatible-updates group with 6 updates ([9a9da0c](https://github.com/Softwareologists/VitArca/commit/9a9da0cc858fb836c1b248b45de57699cc2d1328))
* **deps:** bump the flutter-compatible-updates group with 6 updates ([b0a7eea](https://github.com/Softwareologists/VitArca/commit/b0a7eea0dd5d4185bbbfde8b639d413c5dde329a))
* **deps:** upgrade Riverpod 3, go_router 18, drop cupertino_icons ([35655c4](https://github.com/Softwareologists/VitArca/commit/35655c48da60dd0336737de26d9f5581d6b80321))
* **deps:** upgrade Riverpod 3, go_router 18, drop cupertino_icons ([90614f6](https://github.com/Softwareologists/VitArca/commit/90614f6fdbdc80bc3a01e769dabc8c0a959c1fa7))
* integrate concurrent Dependabot setup ([294aca2](https://github.com/Softwareologists/VitArca/commit/294aca2b9f2ab3810caad4a3129ed142f0033250))
* **main:** release 1.0.2 ([10af487](https://github.com/Softwareologists/VitArca/commit/10af4874c346af20121580d5bb456ea60730a198))
* **main:** release 1.0.2 ([e31dd2b](https://github.com/Softwareologists/VitArca/commit/e31dd2b018e21d2d5c0f729e02f5d7db3030d785))
* **main:** release 1.1.0 ([86c067c](https://github.com/Softwareologists/VitArca/commit/86c067cef2d2985cdd1f952d56f886695cd5c3d4))
* **main:** release 1.1.0 ([7c92aca](https://github.com/Softwareologists/VitArca/commit/7c92acaa45f843c23eb26d5d2d5ec57a700d6b16))
* **main:** release 1.2.0 ([#22](https://github.com/Softwareologists/VitArca/issues/22)) ([4517521](https://github.com/Softwareologists/VitArca/commit/451752105b28f1736c3d47ee475b0682062ac36c))
* prepare protected main with PR checks and Flutter dependency updates ([f9677e8](https://github.com/Softwareologists/VitArca/commit/f9677e8dddd990a884d4bfd8d485e4a34f8f5f5f))
* upgrade release please to native Node.js 24 ([bc3c11c](https://github.com/Softwareologists/VitArca/commit/bc3c11c054e32613c9657d7e8819048855f697fe))

## [1.2.0](https://github.com/Softwareologists/VitArca/compare/v1.1.0...v1.2.0) (2026-12-16)


### Features

* **android:** add an F-Droid build without ML Kit OCR ([34a5a40](https://github.com/Softwareologists/VitArca/commit/34a5a404e3f2d3c27572c01d454c249892e954e9))
* **android:** add an F-Droid build without ML Kit OCR ([53d2758](https://github.com/Softwareologists/VitArca/commit/53d2758427c198530b75d063c27aa1691986f749))


### Bug Fixes

* **ci:** prevent PR verification cache poisoning ([76ab2f5](https://github.com/Softwareologists/VitArca/commit/76ab2f59a1b11061ffa7260334c07452e1dce0a7))
* **ci:** prevent PR verification cache poisoning ([af508ae](https://github.com/Softwareologists/VitArca/commit/af508ae0573c7f407a29665987acdce7b486ab66))
* **ios:** re-enable Swift Package Manager ([c4b34dc](https://github.com/Softwareologists/VitArca/commit/c4b34dc6b7639a6bdec6230b5ebe6e3db2899e12))
* **ios:** re-enable Swift Package Manager ([d3f29b7](https://github.com/Softwareologists/VitArca/commit/d3f29b770b027a2d1cfa3b1dc4fcbb3176a7a12a))
* migrate SQLCipher to SQLite 3 native assets ([dad1261](https://github.com/Softwareologists/VitArca/commit/dad126154bfe82de874c4bc5104dac5f0da9f05c))
* use CocoaPods for unsupported iOS plugins ([c18ab38](https://github.com/Softwareologists/VitArca/commit/c18ab3820b869ec8630518c189a172fd2a8c1ccb))


### Documentation

* preserve existing README content ([febc7c7](https://github.com/Softwareologists/VitArca/commit/febc7c733c4416af44591c34ae7463fb9ce8fd70))
* record protected main verification setup ([cb49085](https://github.com/Softwareologists/VitArca/commit/cb490859c617a3925ff16c2047d62f4875634e26))


### Continuous Integration

* stop release PR verification runs cancelling each other ([#21](https://github.com/Softwareologists/VitArca/issues/21)) ([c7d7b0c](https://github.com/Softwareologists/VitArca/commit/c7d7b0c3b6b29b61120a7377a937441ad9402430))


### Maintenance

* automate conventional commit releases with release please ([29e6baa](https://github.com/Softwareologists/VitArca/commit/29e6baa0d1d10d2b69f8373c8523015f3eac3213))
* cache Android release toolchains and native test dependencies ([1c8a623](https://github.com/Softwareologists/VitArca/commit/1c8a623d93be3d964b38d93ab1cba0f70d3b177c))
* **deps:** bump actions/cache from 5 to 6 ([3106c04](https://github.com/Softwareologists/VitArca/commit/3106c0462fb4d475729be52d9a5aca570f4ad17b))
* **deps:** bump actions/cache from 5 to 6 ([55d183c](https://github.com/Softwareologists/VitArca/commit/55d183c244eda761a4803b4c2639e3c149c8e9db))
* **deps:** bump actions/checkout from 4 to 7 ([c3e3fb3](https://github.com/Softwareologists/VitArca/commit/c3e3fb3817db56595d3a81750368a38b5f47f3a6))
* **deps:** bump actions/checkout from 4 to 7 ([12b74bb](https://github.com/Softwareologists/VitArca/commit/12b74bb481ddd4844d401f94e50aa534213b52eb))
* **deps:** bump actions/download-artifact from 4 to 8 ([9f64dcf](https://github.com/Softwareologists/VitArca/commit/9f64dcfd2d8620c16ba18d76d2f4fef2943701d6))
* **deps:** bump actions/download-artifact from 4 to 8 ([53bfbb9](https://github.com/Softwareologists/VitArca/commit/53bfbb99cdac072cb8cbf25fbb04034265c8928d))
* **deps:** bump actions/upload-artifact from 4 to 7 ([20c3001](https://github.com/Softwareologists/VitArca/commit/20c3001c645950c6b1710920c4e0944d210ee84f))
* **deps:** bump actions/upload-artifact from 4 to 7 ([e5d9ee0](https://github.com/Softwareologists/VitArca/commit/e5d9ee033276616bfde28d027924be65aaa96ed7))
* **deps:** bump android-actions/setup-android from 3 to 4 ([8509f67](https://github.com/Softwareologists/VitArca/commit/8509f678de68f7df66420463e2b4a4ec9d8cbdaf))
* **deps:** bump android-actions/setup-android from 3 to 4 ([a45cbef](https://github.com/Softwareologists/VitArca/commit/a45cbef9f9ef18060fb22b6401b10ad9c4c85971))
* **deps:** bump cupertino_icons from 1.0.9 to 2.0.0 ([6358c95](https://github.com/Softwareologists/VitArca/commit/6358c956944d901563259267250b0a2494f2250e))
* **deps:** bump cupertino_icons from 1.0.9 to 2.0.0 ([b7977d8](https://github.com/Softwareologists/VitArca/commit/b7977d8a796cd36c2417189636c0a9d0f7ffa17f))
* **deps:** bump equatable from 2.1.0 to 3.0.0 ([4b34a87](https://github.com/Softwareologists/VitArca/commit/4b34a872844005d16cafd478960cbe76fb929dee))
* **deps:** bump equatable from 2.1.0 to 3.0.0 ([bcd25f2](https://github.com/Softwareologists/VitArca/commit/bcd25f2f15211297c49725c6f5c241e5c637a910))
* **deps:** bump google_mlkit_text_recognition from 0.15.1 to 1.0.3 ([771ad08](https://github.com/Softwareologists/VitArca/commit/771ad08fa64b7f248921d9bc96a5a72c265fc69d))
* **deps:** bump google_mlkit_text_recognition from 0.15.1 to 1.0.3 ([fccd864](https://github.com/Softwareologists/VitArca/commit/fccd8640c62d6bbd73512506308e2bb5ef387024))
* **deps:** bump pdfrx from 2.6.6 to 3.7.0 ([50bcd7a](https://github.com/Softwareologists/VitArca/commit/50bcd7a016cc8f17cbea05956113a9ab066346fe))
* **deps:** bump pdfrx from 2.6.6 to 3.7.0 ([ed4e1be](https://github.com/Softwareologists/VitArca/commit/ed4e1be4145a033837bd49bfd08ffd639af85ebd))
* **deps:** bump the android-compatible-updates group ([f621914](https://github.com/Softwareologists/VitArca/commit/f62191433b1911cb42907c5c87581447b1149c4d))
* **deps:** bump the android-compatible-updates group in /android with 4 updates ([e5a3243](https://github.com/Softwareologists/VitArca/commit/e5a32437f84c0e53b3317f10f55a585e29d45f28))
* **deps:** bump the flutter-compatible-updates group with 6 updates ([9a9da0c](https://github.com/Softwareologists/VitArca/commit/9a9da0cc858fb836c1b248b45de57699cc2d1328))
* **deps:** bump the flutter-compatible-updates group with 6 updates ([b0a7eea](https://github.com/Softwareologists/VitArca/commit/b0a7eea0dd5d4185bbbfde8b639d413c5dde329a))
* **deps:** upgrade Riverpod 3, go_router 18, drop cupertino_icons ([35655c4](https://github.com/Softwareologists/VitArca/commit/35655c48da60dd0336737de26d9f5581d6b80321))
* **deps:** upgrade Riverpod 3, go_router 18, drop cupertino_icons ([90614f6](https://github.com/Softwareologists/VitArca/commit/90614f6fdbdc80bc3a01e769dabc8c0a959c1fa7))
* integrate concurrent Dependabot setup ([294aca2](https://github.com/Softwareologists/VitArca/commit/294aca2b9f2ab3810caad4a3129ed142f0033250))
* **main:** release 1.0.2 ([10af487](https://github.com/Softwareologists/VitArca/commit/10af4874c346af20121580d5bb456ea60730a198))
* **main:** release 1.0.2 ([e31dd2b](https://github.com/Softwareologists/VitArca/commit/e31dd2b018e21d2d5c0f729e02f5d7db3030d785))
* **main:** release 1.1.0 ([86c067c](https://github.com/Softwareologists/VitArca/commit/86c067cef2d2985cdd1f952d56f886695cd5c3d4))
* **main:** release 1.1.0 ([7c92aca](https://github.com/Softwareologists/VitArca/commit/7c92acaa45f843c23eb26d5d2d5ec57a700d6b16))
* prepare protected main with PR checks and Flutter dependency updates ([f9677e8](https://github.com/Softwareologists/VitArca/commit/f9677e8dddd990a884d4bfd8d485e4a34f8f5f5f))
* upgrade release please to native Node.js 24 ([bc3c11c](https://github.com/Softwareologists/VitArca/commit/bc3c11c054e32613c9657d7e8819048855f697fe))

## [1.1.0](https://github.com/Softwareologists/VitArca/compare/v1.0.2...v1.1.0) (2026-12-16)


### Features

* **android:** add an F-Droid build without ML Kit OCR ([34a5a40](https://github.com/Softwareologists/VitArca/commit/34a5a404e3f2d3c27572c01d454c249892e954e9))
* **android:** add an F-Droid build without ML Kit OCR ([53d2758](https://github.com/Softwareologists/VitArca/commit/53d2758427c198530b75d063c27aa1691986f749))


### Bug Fixes

* **ci:** prevent PR verification cache poisoning ([76ab2f5](https://github.com/Softwareologists/VitArca/commit/76ab2f59a1b11061ffa7260334c07452e1dce0a7))
* **ci:** prevent PR verification cache poisoning ([af508ae](https://github.com/Softwareologists/VitArca/commit/af508ae0573c7f407a29665987acdce7b486ab66))
* migrate SQLCipher to SQLite 3 native assets ([dad1261](https://github.com/Softwareologists/VitArca/commit/dad126154bfe82de874c4bc5104dac5f0da9f05c))


### Documentation

* preserve existing README content ([febc7c7](https://github.com/Softwareologists/VitArca/commit/febc7c733c4416af44591c34ae7463fb9ce8fd70))
* record protected main verification setup ([cb49085](https://github.com/Softwareologists/VitArca/commit/cb490859c617a3925ff16c2047d62f4875634e26))


### Maintenance

* cache Android release toolchains and native test dependencies ([1c8a623](https://github.com/Softwareologists/VitArca/commit/1c8a623d93be3d964b38d93ab1cba0f70d3b177c))
* **deps:** bump actions/cache from 5 to 6 ([3106c04](https://github.com/Softwareologists/VitArca/commit/3106c0462fb4d475729be52d9a5aca570f4ad17b))
* **deps:** bump actions/cache from 5 to 6 ([55d183c](https://github.com/Softwareologists/VitArca/commit/55d183c244eda761a4803b4c2639e3c149c8e9db))
* **deps:** bump actions/checkout from 4 to 7 ([c3e3fb3](https://github.com/Softwareologists/VitArca/commit/c3e3fb3817db56595d3a81750368a38b5f47f3a6))
* **deps:** bump actions/checkout from 4 to 7 ([12b74bb](https://github.com/Softwareologists/VitArca/commit/12b74bb481ddd4844d401f94e50aa534213b52eb))
* **deps:** bump actions/download-artifact from 4 to 8 ([9f64dcf](https://github.com/Softwareologists/VitArca/commit/9f64dcfd2d8620c16ba18d76d2f4fef2943701d6))
* **deps:** bump actions/download-artifact from 4 to 8 ([53bfbb9](https://github.com/Softwareologists/VitArca/commit/53bfbb99cdac072cb8cbf25fbb04034265c8928d))
* **deps:** bump actions/upload-artifact from 4 to 7 ([20c3001](https://github.com/Softwareologists/VitArca/commit/20c3001c645950c6b1710920c4e0944d210ee84f))
* **deps:** bump actions/upload-artifact from 4 to 7 ([e5d9ee0](https://github.com/Softwareologists/VitArca/commit/e5d9ee033276616bfde28d027924be65aaa96ed7))
* **deps:** bump android-actions/setup-android from 3 to 4 ([8509f67](https://github.com/Softwareologists/VitArca/commit/8509f678de68f7df66420463e2b4a4ec9d8cbdaf))
* **deps:** bump android-actions/setup-android from 3 to 4 ([a45cbef](https://github.com/Softwareologists/VitArca/commit/a45cbef9f9ef18060fb22b6401b10ad9c4c85971))
* **deps:** bump cupertino_icons from 1.0.9 to 2.0.0 ([6358c95](https://github.com/Softwareologists/VitArca/commit/6358c956944d901563259267250b0a2494f2250e))
* **deps:** bump cupertino_icons from 1.0.9 to 2.0.0 ([b7977d8](https://github.com/Softwareologists/VitArca/commit/b7977d8a796cd36c2417189636c0a9d0f7ffa17f))
* **deps:** bump equatable from 2.1.0 to 3.0.0 ([4b34a87](https://github.com/Softwareologists/VitArca/commit/4b34a872844005d16cafd478960cbe76fb929dee))
* **deps:** bump equatable from 2.1.0 to 3.0.0 ([bcd25f2](https://github.com/Softwareologists/VitArca/commit/bcd25f2f15211297c49725c6f5c241e5c637a910))
* **deps:** bump google_mlkit_text_recognition from 0.15.1 to 1.0.3 ([771ad08](https://github.com/Softwareologists/VitArca/commit/771ad08fa64b7f248921d9bc96a5a72c265fc69d))
* **deps:** bump google_mlkit_text_recognition from 0.15.1 to 1.0.3 ([fccd864](https://github.com/Softwareologists/VitArca/commit/fccd8640c62d6bbd73512506308e2bb5ef387024))
* **deps:** bump pdfrx from 2.6.6 to 3.7.0 ([50bcd7a](https://github.com/Softwareologists/VitArca/commit/50bcd7a016cc8f17cbea05956113a9ab066346fe))
* **deps:** bump pdfrx from 2.6.6 to 3.7.0 ([ed4e1be](https://github.com/Softwareologists/VitArca/commit/ed4e1be4145a033837bd49bfd08ffd639af85ebd))
* **deps:** bump the android-compatible-updates group ([f621914](https://github.com/Softwareologists/VitArca/commit/f62191433b1911cb42907c5c87581447b1149c4d))
* **deps:** bump the android-compatible-updates group in /android with 4 updates ([e5a3243](https://github.com/Softwareologists/VitArca/commit/e5a32437f84c0e53b3317f10f55a585e29d45f28))
* **deps:** bump the flutter-compatible-updates group with 6 updates ([9a9da0c](https://github.com/Softwareologists/VitArca/commit/9a9da0cc858fb836c1b248b45de57699cc2d1328))
* **deps:** bump the flutter-compatible-updates group with 6 updates ([b0a7eea](https://github.com/Softwareologists/VitArca/commit/b0a7eea0dd5d4185bbbfde8b639d413c5dde329a))
* **deps:** upgrade Riverpod 3, go_router 18, drop cupertino_icons ([35655c4](https://github.com/Softwareologists/VitArca/commit/35655c48da60dd0336737de26d9f5581d6b80321))
* **deps:** upgrade Riverpod 3, go_router 18, drop cupertino_icons ([90614f6](https://github.com/Softwareologists/VitArca/commit/90614f6fdbdc80bc3a01e769dabc8c0a959c1fa7))
* integrate concurrent Dependabot setup ([294aca2](https://github.com/Softwareologists/VitArca/commit/294aca2b9f2ab3810caad4a3129ed142f0033250))
* prepare protected main with PR checks and Flutter dependency updates ([f9677e8](https://github.com/Softwareologists/VitArca/commit/f9677e8dddd990a884d4bfd8d485e4a34f8f5f5f))
* upgrade release please to native Node.js 24 ([bc3c11c](https://github.com/Softwareologists/VitArca/commit/bc3c11c054e32613c9657d7e8819048855f697fe))

## [1.0.2](https://github.com/Softwareologists/VitArca/compare/v1.0.1...v1.0.2) (2026-12-16)


### Bug Fixes

* use CocoaPods for unsupported iOS plugins ([c18ab38](https://github.com/Softwareologists/VitArca/commit/c18ab3820b869ec8630518c189a172fd2a8c1ccb))


### Maintenance

* automate conventional commit releases with release please ([29e6baa](https://github.com/Softwareologists/VitArca/commit/29e6baa0d1d10d2b69f8373c8523015f3eac3213))
