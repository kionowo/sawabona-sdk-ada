#!/usr/bin/env bash
# Pack the release archive of the Ada SDK for the target the kernel was
# fetched for:
#
#   dist/sawabona-sdk-ada-<version>-<target>.tar.gz
#
# with one top-level directory, sawabona-sdk-ada-<version>-<target>/. The
# archive is self-contained: the Ada records mirror the C SDK's structs field
# for field, so the package ships with the C SDK it was checked against rather
# than asking for a second archive that could be another version.
#
#   sawabona.gpr                        with "sawabona.gpr"; in a consumer project
#   src/                                this package's Ada sources, compiled by
#                                       the consumer's GNAT (an .ali is tied to
#                                       one compiler version; sources are not)
#   include/sawabona.h                  the C SDK's header
#   include/sawabona_proof.h            the kernel's header, byte for byte
#   lib/libsawabona.a                   the C SDK (static)
#   lib/libsawabona_proof_ffi.{so,a}    the kernel, as released (shared + static)
#   lib/native-static-libs.txt          what the static kernel needs after it
#   examples/                           the program the consumer smoke test builds
#   LICENSE NOTICE README.md RELEASE-NOTES.md BUILD-INFO
#
# Run after `make c-sdk header` (or `make dist`, which does both). Only a
# kernel that scripts/fetch-ffi.sh fetched and checked is packed.
#
# Usage: scripts/package.sh <version> <c-sdk-version> <c-sdk-dir> [ffi-prefix]
# Env:   SOURCE_DATE_EPOCH  archive timestamps (default: the last commit's time)
set -euo pipefail

usage="usage: package.sh <version> <c-sdk-version> <c-sdk-dir> [ffi-prefix]"
version="${1:?$usage}"
c_version="${2:?$usage}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
csdk="$(cd "${3:?$usage}" && pwd)"
ffi="${4:-third_party/sawabona-proof-ffi}"
case "$ffi" in /*) ;; *) ffi="$root/$ffi" ;; esac
cd "$root"

[ "$(cat VERSION)" = "$version" ] || {
  echo "error: VERSION says $(cat VERSION), asked to pack $version" >&2; exit 1; }
[ -f "docs/RELEASE-NOTES-$version.md" ] || {
  echo "error: no docs/RELEASE-NOTES-$version.md" >&2; exit 1; }
[ "$(cat "$csdk/VERSION" 2>/dev/null)" = "$c_version" ] || {
  echo "error: the C SDK at $csdk is not version $c_version" >&2; exit 1; }
[ -f "$ffi/.release" ] || {
  echo "error: $ffi was not fetched by scripts/fetch-ffi.sh (no .release)" >&2; exit 1; }
read -r _ ffi_version target _ < "$ffi/.release"
case "$target" in
  *-linux-gnu) dylib=libsawabona_proof_ffi.so ;;
  *) echo "error: no package layout for $target" >&2; exit 1 ;;
esac
[ -f "$csdk/build/libsawabona.a" ] || {
  echo "error: $csdk/build/libsawabona.a missing: run make c-sdk" >&2; exit 1; }
cmp -s include/sawabona.h "$csdk/include/sawabona.h" || {
  echo "error: include/sawabona.h is not the C SDK's: run make header" >&2; exit 1; }
cmp -s "$csdk/include/sawabona_proof.h" "$ffi/include/sawabona_proof.h" || {
  echo "error: the C SDK's sawabona_proof.h is not the fetched kernel's: run make c-sdk" >&2; exit 1; }
n=$(wc -l < "$ffi/NOTICE")
tail -n "$n" NOTICE | cmp -s - "$ffi/NOTICE" || {
  echo "error: NOTICE does not end with the kernel's NOTICE" >&2; exit 1; }
python3 -I - "$csdk/NOTICE" NOTICE <<'PY'
import sys
c = open(sys.argv[1], encoding="utf-8").read().split("\n---")[0].rstrip()
if c not in open(sys.argv[2], encoding="utf-8").read():
    sys.exit("error: NOTICE does not carry the C SDK's notice")
PY

native="$(tr -d '\r\n' < "$ffi/lib/native-static-libs.txt")"
[[ "$native" =~ ^[A-Za-z0-9_.:/+=\ -]+$ ]] || {
  echo "error: lib/native-static-libs.txt holds unexpected characters" >&2; exit 1; }
gpr_native="$(printf '%s\n' $native | sed 's/.*/"&"/' | paste -sd, - | sed 's/,/, /g')"

name="sawabona-sdk-ada-${version}-${target}"
stage="dist/stage/$name"
rm -rf dist/stage "dist/$name.tar.gz"
mkdir -p "$stage/src" "$stage/include" "$stage/lib" "$stage/examples"

sed -e "s|@VERSION@|$version|g" -e "s|@NATIVE_STATIC_LIBS@|$gpr_native|" \
    packaging/sawabona.gpr.in > "$stage/sawabona.gpr"
install -m 0644 src/sawabona.ads src/sawabona.adb \
        src/sawabona_proof_ffi.ads src/sawabona_proof_ffi.adb "$stage/src/"
install -m 0644 include/sawabona.h "$ffi/include/sawabona_proof.h" "$stage/include/"
install -m 0644 "$csdk/build/libsawabona.a" "$ffi/lib/libsawabona_proof_ffi.a" \
        "$ffi/lib/native-static-libs.txt" "$stage/lib/"
install -m 0755 "$ffi/lib/$dylib" "$stage/lib/"
install -m 0644 examples/sawabona_smoke.adb examples/smoke.gpr "$stage/examples/"
install -m 0644 LICENSE NOTICE README.md "$stage/"
install -m 0644 "docs/RELEASE-NOTES-$version.md" "$stage/RELEASE-NOTES.md"
{
  echo "sawabona-sdk-ada $version $target"
  echo "commit $(git rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "sawabona-sdk-c $c_version commit $(git -C "$csdk" rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "sawabona-proof-ffi $ffi_version (release sawabona-proof-ffi-v$ffi_version)"
} > "$stage/BUILD-INFO"
find "$stage" -type f ! -name "$dylib" -exec chmod 0644 {} +

epoch="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || date +%s)}"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$epoch" \
    --format=gnu -C dist/stage -cf - "$name" | gzip -9n > "dist/$name.tar.gz"
rm -rf dist/stage
echo "dist/$name.tar.gz"
tar -tzvf "dist/$name.tar.gz"
