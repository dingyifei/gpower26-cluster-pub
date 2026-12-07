#!/usr/bin/env bash
# Linux port: extract one logical partition from a dump of `super`, in place of AOSP's lpunpack (not packaged for
# Ubuntu/Debian). Reads the extents with the repo's own linux/tools/lptool.py and copies them with dd.
#
#   linux/host/lpextract.sh <super.img> <name> [out.img]      e.g. vendor_dlkm_a -> linux/work/stock/vendor_dlkm_a.img
#
# A sparse super image is converted to raw first (simg2img, android-sdk-libsparse-utils). Read-only on the input.
set -Eeuo pipefail
SUPER=${1:?usage: lpextract.sh <super.img> <name> [out.img]}; NAME=${2:?partition name}; OUT=${3:-$NAME.img}
HERE=$(cd "$(dirname "$0")" && pwd)
LPTOOL=${LPTOOL:-$HERE/../tools/lptool.py}
if [ "$(od -An -tx1 -N4 "$SUPER" | tr -d ' \n')" = 3aff26ed ]; then   # Android sparse image magic
  RAW=$(mktemp "${TMPDIR:-/tmp}/super.raw.XXXXXX"); trap 'rm -f "$RAW"' EXIT
  echo "sparse image: converting to raw ($RAW)"; simg2img "$SUPER" "$RAW"; SUPER=$RAW
fi
python3 "$LPTOOL" map "$SUPER" "$NAME" > "$OUT.map" || { rm -f "$OUT.map"; echo "lptool: no partition $NAME" >&2; exit 1; }
[ -s "$OUT.map" ] || { rm -f "$OUT.map"; echo "$NAME has no extents (empty partition)" >&2; exit 1; }
: > "$OUT"
# map lines: logical_start sectors super_sector (512-byte sectors)
while read -r logical sectors phys; do
  dd if="$SUPER" of="$OUT" bs=1M iflag=skip_bytes,count_bytes oflag=seek_bytes conv=notrunc status=none \
     skip=$((phys * 512)) seek=$((logical * 512)) count=$((sectors * 512))
done < "$OUT.map"
rm -f "$OUT.map"
echo "$NAME -> $OUT ($(stat -c %s "$OUT") bytes)"
