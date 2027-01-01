#!/usr/bin/env bash
# Regenerates assets/licenses/ from upstream licence files: the native
# libraries that build hooks compile or download, and the Android libraries
# that Gradle resolves. Flutter lists the Dart packages and the engine itself.
# Run it again whenever sqlite3, pdfium_dart, flutter_onnxruntime, or an Android
# dependency changes.
#
# Usage: tool/licenses/collect.sh <gradle-dependency-report>
#   The report comes from, in android/:
#   ./gradlew :app:dependencies --configuration releaseRuntimeClasspath --no-daemon -q
#
# Needs gh (authenticated), curl, unzip, python3 and the Gradle cache that the
# Play build filled (~/.gradle/caches/modules-2/files-2.1).
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
report=$(realpath "${1:?Usage: tool/licenses/collect.sh <gradle-dependency-report>}")
gradle_cache=${GRADLE_CACHE:-$HOME/.gradle/caches/modules-2/files-2.1}
out="$repo_root/assets/licenses"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sqlite3_version=$(awk '/^  sqlite3:$/{f=1} f&&/version:/{gsub(/"/,"",$2);print $2;exit}' "$repo_root/pubspec.lock")
pdfium_dart_version=$(awk '/^  pdfium_dart:$/{f=1} f&&/version:/{gsub(/"/,"",$2);print $2;exit}' "$repo_root/pubspec.lock")
pdfium_release=$(sed -n "s/^const pdfiumRelease = '\(.*\)';$/\1/p" \
  "${PUB_CACHE:-$HOME/.pub-cache}/hosted/pub.dev/pdfium_dart-$pdfium_dart_version/lib/src/pdfium_archive_integrity.dart" \
  | sed 's/%2F/\//')

gh_file() { gh api "repos/$1/contents/$2?ref=$3" --jq .content | base64 -d; }

sqlite3_tag="sqlite3-$sqlite3_version"
sqlcipher_version=$(gh_file simolus3/sqlite3.dart tool/compile/download_sqlite.dart "$sqlite3_tag" \
  | sed -nE "s/^const sqlcipher4?Version = '([^']+)';$/\1/p" | head -1)
openssl_version=$(gh_file simolus3/sqlite3.dart tool/openssl_version "$sqlite3_tag" | tr -d '[:space:]')

cp "$out/medlineplus.txt" "$work/medlineplus.txt"
cp "$out/archivo.txt" "$work/archivo.txt"
cp "$out/bge-micro-v2.txt" "$work/bge-micro-v2.txt"
rm -rf "$out"
mkdir -p "$out"
cp "$work/medlineplus.txt" "$out/medlineplus.txt"
cp "$work/archivo.txt" "$out/archivo.txt"
cp "$work/bge-micro-v2.txt" "$out/bge-micro-v2.txt"
gh_file sqlcipher/sqlcipher LICENSE.md "v$sqlcipher_version" > "$out/sqlcipher.txt"
gh_file openssl/openssl LICENSE.txt "openssl-$openssl_version" > "$out/openssl.txt"
onnxruntime_version=$(sed -nE 's/.*com\.microsoft\.onnxruntime:onnxruntime-android:([0-9.]+).*/\1/p' "$report" | head -1)
gh_file microsoft/onnxruntime LICENSE "v$onnxruntime_version" > "$out/onnxruntime.txt"

gh release download "$pdfium_release" --repo bblanchon/pdfium-binaries \
  --pattern pdfium-android-arm64.tgz --dir "$work"
tar -xzf "$work/pdfium-android-arm64.tgz" -C "$work" LICENSE licenses
cp "$work/LICENSE" "$out/pdfium-binaries.txt"
for f in "$work"/licenses/*; do
  if iconv -f UTF-8 -t UTF-8 "$f" > /dev/null 2>&1; then
    cp "$f" "$out/pdfium_$(basename "$f")"
  else
    iconv -f ISO-8859-1 -t UTF-8 "$f" > "$out/pdfium_$(basename "$f")"
  fi
done

python3 -I - "$report" "$gradle_cache" "$out" "$sqlcipher_version" "$openssl_version" "$pdfium_release" "$onnxruntime_version" <<'EOF'
import glob, gzip, json, os, re, subprocess, sys

report, cache, out, sqlcipher_version, openssl_version, pdfium_release, onnxruntime_version = sys.argv[1:]

ml_kit_groups = ('com.google.mlkit', 'com.google.android.gms', 'com.google.android.odml')
ml_kit_apache = ('com.google.firebase', 'com.google.android.datatransport',
                 'com.getkeepsafe.relinker', 'javax.inject')
listed_apart = {'com.microsoft.onnxruntime:onnxruntime-android',
                'org.checkerframework:checker-qual',
                'androidx.health.connect:connect-client-external-protobuf'}

artifacts = set()
for line in open(report):
    if '(c)' in line:
        continue
    m = re.search(r'([\w.-]+):([\w.-]+):(\S+)(?: -> (\S+))?', line)
    if m and not m.group(1).startswith('io.flutter'):
        artifacts.add((m.group(1), m.group(2), m.group(4) or m.group(3)))

def coord(a):
    return ':'.join(a)

def archive(a):
    group, name, version = a
    hits = glob.glob(f'{cache}/{group}/{name}/{version}/*/{name}-{version}.aar') + \
        glob.glob(f'{cache}/{group}/{name}/{version}/*/{name}-{version}.jar')
    if not hits:
        sys.exit(f'collect: {coord(a)} is not in the Gradle cache; build the Play APK first.')
    return hits[0]

def unzip(path, member):
    return subprocess.run(['unzip', '-p', path, member], check=True,
                          capture_output=True).stdout.decode('utf-8')

def find(group, name):
    return next(a for a in artifacts if a[0] == group and a[1] == name)

apache = unzip(archive(find('androidx.health.connect', 'connect-client')),
               'META-INF/androidx/health/connect/connect-client/LICENSE.txt')
ml_kit = sorted(a for a in artifacts if a[0] in ml_kit_groups)
ml_kit_apache_libs = sorted(a for a in artifacts if a[0] in ml_kit_apache)
android = sorted(a for a in artifacts
                 if a[0] not in ml_kit_groups + ml_kit_apache
                 and f'{a[0]}:{a[1]}' not in listed_apart)

with open(f'{out}/android.txt', 'w') as f:
    f.write('The Android app uses these libraries under the Apache License, '
            'Version 2.0: ' + ', '.join(coord(a) for a in android) + '\n\n' + apache)
protobuf = find('androidx.health.connect', 'connect-client-external-protobuf')
with open(f'{out}/android_protobuf.txt', 'w') as f:
    f.write(f'Protocol Buffers, bundled in {coord(protobuf)}\n\n' +
            unzip(archive(protobuf),
                  'META-INF/androidx/health/connect/connect-client-external-protobuf/LICENSE.txt'))
checker = find('org.checkerframework', 'checker-qual')
with open(f'{out}/android_checker_qual.txt', 'w') as f:
    f.write(f'Checker Framework qualifiers, {coord(checker)}\n\n' +
            unzip(archive(checker), 'META-INF/LICENSE.txt'))

libraries = {}
for a in ml_kit:
    path = archive(a)
    index = json.loads(unzip(path, 'third_party_licenses.json'))
    raw = subprocess.run(['unzip', '-p', path, 'third_party_licenses.txt'],
                         check=True, capture_output=True).stdout
    for name, span in index.items():
        text = raw[span['start']:span['start'] + span['length']].decode('utf-8')
        texts = libraries.setdefault(name, [])
        if text not in texts:
            texts.append(text)
ml_kit_bundle = {
    'notice': 'Google ML Kit text recognition is used under the ML Kit Terms of '
              'Service (https://developers.google.com/ml-kit/terms). Only the Google '
              'Play build includes it.\n\nComponents:\n' +
              ', '.join(coord(a) for a in ml_kit) +
              '\n\nThese libraries come with ML Kit and are used under the Apache '
              'License, Version 2.0, whose text is listed under Android libraries: ' +
              ', '.join(coord(a) for a in ml_kit_apache_libs),
    'libraries': dict(sorted(libraries.items())),
}
with gzip.open(f'{out}/mlkit.json.gz', 'wt', encoding='utf-8') as f:
    json.dump(ml_kit_bundle, f)

pdfium_parts = sorted(n for n in os.listdir(out) if n.startswith('pdfium_'))
pdfium_titles = {'pdfium_pdfium.txt': 'PDFium'}
index = [
    {'package': 'SQLCipher', 'title': f'SQLCipher {sqlcipher_version}', 'file': 'sqlcipher.txt'},
    {'package': 'OpenSSL', 'title': f'OpenSSL {openssl_version}, built into SQLCipher', 'file': 'openssl.txt'},
    {'package': 'PDFium', 'title': f'PDFium binaries {pdfium_release}', 'file': 'pdfium-binaries.txt'},
] + [
    {'package': 'PDFium',
     'title': pdfium_titles.get(n, os.path.splitext(n[len('pdfium_'):])[0] + ', built into PDFium'),
     'file': n}
    for n in pdfium_parts
] + [
    {'package': 'ONNX Runtime', 'title': f'ONNX Runtime {onnxruntime_version}', 'file': 'onnxruntime.txt'},
    {'package': 'bge-micro-v2', 'title': 'bge-micro-v2, the base of the bundled test name model', 'file': 'bge-micro-v2.txt'},
    {'package': 'Android libraries', 'file': 'android.txt'},
    {'package': 'Android libraries', 'file': 'android_protobuf.txt'},
    {'package': 'Android libraries', 'file': 'android_checker_qual.txt'},
    {'package': 'MedlinePlus', 'title': 'MedlinePlus medical test information (public domain)', 'file': 'medlineplus.txt'},
    {'package': 'Archivo', 'title': 'Archivo font family (SIL Open Font License 1.1)', 'file': 'archivo.txt'},
]
with open(f'{out}/index.json', 'w') as f:
    json.dump(index, f, indent=2)
    f.write('\n')
print(f'collect: {len(index)} entries, {len(android)} Apache artifacts, '
      f'{len(libraries)} ML Kit libraries')
EOF
