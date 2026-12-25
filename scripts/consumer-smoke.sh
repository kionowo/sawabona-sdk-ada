#!/usr/bin/env bash
# Consumer smoke test of a sawabona-sdk-ada release archive: extract it in an
# empty directory, away from this checkout, and build the example it carries
# with exactly the command the README gives, then run it. The example checks
# the kernel's golden proof and the package's entitlement KAT.
#
#   1. gprbuild, shared kernel   GPR_PROJECT_PATH=<archive> gprbuild -P smoke.gpr
#   2. gprbuild, static kernel   ... -XSAWABONA_KERNEL=static: no
#                                libsawabona_proof_ffi needed at run time
#
# The SDK's own Ada objects go to a directory outside the archive
# (-XSAWABONA_OBJ_DIR), so the extracted tree is left as it came.
#
# Needs GNAT, gprbuild, and the libcurl, cJSON and libsodium development
# packages.
#
# Usage: scripts/consumer-smoke.sh <archive.tar.gz>
set -euo pipefail

archive="${1:?usage: consumer-smoke.sh <archive.tar.gz>}"
[ -f "$archive" ] || { echo "error: no archive at $archive" >&2; exit 1; }
archive="$(cd "$(dirname "$archive")" && pwd)/$(basename "$archive")"

work="$(mktemp -d)"
trap 'chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
cd "$work"

tar -xzf "$archive"
top="$(tar -tzf "$archive" | sed -n '1s|/.*||p')"
sdk="$work/$top"
[ -f "$sdk/sawabona.gpr" ] || { echo "error: $top/sawabona.gpr missing" >&2; exit 1; }
chmod -R a-w "$sdk"
cp -R "$sdk/examples" "$work/app"
chmod -R u+w "$work/app"
cd "$work/app"

needed() { readelf -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'; }
export GPR_PROJECT_PATH="$sdk"

echo "== 1. gprbuild, shared kernel"
gprbuild -q -p -P smoke.gpr -XSAWABONA_OBJ_DIR="$work/obj-shared"
./obj/sawabona_smoke
needed obj/sawabona_smoke | grep -qx 'libsawabona_proof_ffi.so' || {
  echo "error: the shared build does not load libsawabona_proof_ffi.so" >&2; exit 1; }

echo "== 2. gprbuild, static kernel"
rm -rf obj
gprbuild -q -p -P smoke.gpr -XSAWABONA_OBJ_DIR="$work/obj-static" -XSAWABONA_KERNEL=static
./obj/sawabona_smoke
if needed obj/sawabona_smoke | grep -q sawabona_proof_ffi; then
  echo "error: the static-kernel build still loads libsawabona_proof_ffi" >&2; exit 1
fi

chmod -R u+w "$sdk"
echo "consumer smoke OK: $(basename "$archive")"
