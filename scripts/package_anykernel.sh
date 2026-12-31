#!/usr/bin/env bash
# Build a kernel-only AnyKernel3 flashable ZIP from out/GaleAether/Image.gz.
# The ZIP replaces only the kernel inside the active boot partition; it does not
# include or flash modules, vendor_boot, vendor_dlkm, system_dlkm or dtbo.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

SRC="${GALE_ARTIFACT_DIR:-$GALE_PROJECT_ROOT/out/GaleAether}"
TEMPLATE="${GALE_ANYKERNEL_TEMPLATE:-$GALE_PROJECT_ROOT/anykernel}"
ZIP_NAME="${GALE_ANYKERNEL_NAME:-GaleAether-${KERNEL_VERSION}-gale-AnyKernel3.zip}"
case "$ZIP_NAME" in
    *.zip) ;;
    *) ZIP_NAME="${ZIP_NAME}.zip" ;;
esac

require_dir "$SRC"
require_dir "$TEMPLATE"
require_file "$SRC/Image.gz"
require_file "$TEMPLATE/anykernel.sh"
require_file "$TEMPLATE/tools/ak3-core.sh"
require_file "$TEMPLATE/META-INF/com/google/android/update-binary"
require_file "$TEMPLATE/META-INF/com/google/android/updater-script"
require_file "$TEMPLATE/LICENSE"

# Resolve output path to absolute so zip works after cd into staging dir.
SRC="$(cd "$SRC" && pwd)"
ZIP="$SRC/$ZIP_NAME"

# Keep the display string in sync with the packaged build.
kv() {
    local file="$1" key="$2"
    [ -f "$file" ] || return 0
    sed -n "s/^${key}=//p" "$file" | head -n 1
}
build_kver="$(kv "$SRC/build-info.txt" KERNEL_VERSION)"
[ -n "$build_kver" ] || build_kver="$KERNEL_VERSION"
kernel_string="GaleAether ${build_kver} for Redmi 13C / POCO C65 (gale/gust)"

staging="$(mktemp -d "${TMPDIR:-/tmp}/galeaether-ak3.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

cp -a "$TEMPLATE/." "$staging/"
rm -f "$staging/Image.gz" "$staging"/*.dtb "$staging"/*.dtbo "$staging"/dtbo.img
cp -f "$SRC/Image.gz" "$staging/Image.gz"

python3 - "$staging/anykernel.sh" "$kernel_string" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
kernel_string = sys.argv[2]
lines = path.read_text(encoding="utf-8").splitlines()
found = False
out = []
for line in lines:
    if line.startswith("kernel.string="):
        out.append("kernel.string=" + kernel_string)
        found = True
    else:
        out.append(line)
if not found:
    raise SystemExit("ERROR: kernel.string not found in anykernel.sh template")
path.write_text("\n".join(out) + "\n", encoding="utf-8")
PY

rm -f "$ZIP" "$ZIP.sha256"
# Deterministic ZIP writer (no external zip dependency, preserves Unix modes).
python3 - "$staging" "$ZIP" <<'PY'
import stat
import sys
import zipfile
from pathlib import Path

root = Path(sys.argv[1])
out = Path(sys.argv[2])
files = []
for path in root.rglob("*"):
    rel = path.relative_to(root).as_posix()
    if not path.is_file() or path.is_symlink():
        continue
    if rel.startswith(".git/") or rel == "README.md" or path.name == "placeholder" or path.suffix == ".swp":
        continue
    files.append((rel, path))
files.sort()

with zipfile.ZipFile(out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for rel, path in files:
        mode = path.stat().st_mode & 0o777
        if mode & 0o111:
            mode |= 0o755
        else:
            mode |= 0o644
        info = zipfile.ZipInfo(rel, date_time=(1980, 1, 1, 0, 0, 0))
        info.create_system = 3
        info.external_attr = ((stat.S_IFREG | mode) << 16)
        info.compress_type = zipfile.ZIP_DEFLATED
        zf.writestr(info, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
PY

"$GALE_PROJECT_ROOT/scripts/verify_anykernel.sh" "$ZIP" "$SRC/Image.gz"
(
    cd "$SRC"
    sha256sum "$ZIP_NAME" > "$ZIP_NAME.sha256"
)

log "AnyKernel3 ZIP created: $ZIP"
echo "anykernel_zip=$ZIP_NAME"
echo "anykernel_zip_bytes=$(stat -c %s "$ZIP")"
echo "anykernel_zip_sha256=$(cut -d' ' -f1 "$ZIP.sha256" 2>/dev/null || true)"
