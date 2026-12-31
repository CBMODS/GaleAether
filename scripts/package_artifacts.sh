#!/usr/bin/env bash
# Package only generated build artifacts into the required GaleAether layout:
#   GaleAether/{Image.gz, dtb/, dtbo.img, modules/, kernel-uapi-headers.tar.gz,
#               build-info.txt, SHA256SUMS}
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

ensure_state

DIST="$KERNEL_WORKDIR/out/$DEVICE/dist"
INTERMEDIATE="$KERNEL_WORKDIR/out/dist/$DEVICE_MODULES_DIR"
SRC="$GALE_ARTIFACT_DIR"

require_dir "$DIST"

rm -rf "$SRC"
mkdir -p "$SRC/dtb" "$SRC/modules"

require_file "$DIST/Image.gz"
require_file "$DIST/dtbo.img"
require_file "$DIST/kernel-uapi-headers.tar.gz"

cp -f "$DIST/Image.gz" "$SRC/Image.gz"
cp -f "$DIST/dtbo.img" "$SRC/dtbo.img"
cp -f "$DIST/kernel-uapi-headers.tar.gz" "$SRC/kernel-uapi-headers.tar.gz"
tar -tzf "$SRC/kernel-uapi-headers.tar.gz" >/dev/null || die "kernel-uapi-headers.tar.gz is not a valid gzip tar"

# DTB / DTBO overlay files.
if [ -d "$INTERMEDIATE/${DEVICE}.user" ]; then
    find "$INTERMEDIATE/${DEVICE}.user" -maxdepth 1 -type f \( -name '*.dtb' -o -name '*.dtbo' \) \
        -exec cp -a {} "$SRC/dtb/" \; 2>/dev/null || true
fi
cp -an "$DIST"/*.dtb "$SRC/dtb/" 2>/dev/null || true
if [ -f "$DIST/gale-overlay.dtbo" ]; then
    cp -a "$DIST/gale-overlay.dtbo" "$SRC/dtb/"
elif [ -f "$INTERMEDIATE/${DEVICE}.user/gale-overlay.dtbo" ]; then
    cp -a "$INTERMEDIATE/${DEVICE}.user/gale-overlay.dtbo" "$SRC/dtb/"
fi
require_file "$SRC/dtb/gale.dtb"
if [ ! -f "$SRC/dtb/gale-overlay.dtbo" ]; then
    warn "gale-overlay.dtbo not found in dist/intermediate output"
fi

# Classify modules using config/modules.json (mp_gale gale 17.0 ROM map).
python3 - "$DIST" "$GALE_PROJECT_ROOT/config/modules.json" "$SRC/modules" <<'PY'
import json
import shutil
import sys
from pathlib import Path

dist = Path(sys.argv[1])
mapping = json.loads(Path(sys.argv[2]).read_text())
out = Path(sys.argv[3])

for d in ("system_dlkm", "vendor_dlkm", "vendor_ramdisk", "misc"):
    (out / d).mkdir(parents=True, exist_ok=True)

files = {p.name: p for p in sorted(dist.glob("*.ko"))}
if not files:
    print("ERROR: no .ko modules found in dist", file=sys.stderr)
    sys.exit(1)

placed = {}
missing = {}
counts = {}

def copy_to(subdir, name):
    dest = out / subdir / name
    if dest.exists():
        return dest
    shutil.copy2(files[name], dest)
    placed[name] = dest
    return dest

# system_dlkm
ok = 0
missing_sys = []
for name in mapping.get("system_dlkm", []):
    if name in files:
        copy_to("system_dlkm", name)
        ok += 1
    else:
        missing_sys.append(name)
counts["system_dlkm"] = ok

# vendor_dlkm
ok = 0
missing_vdl = []
for name in mapping.get("vendor_dlkm", []):
    if name in files:
        copy_to("vendor_dlkm", name)
        ok += 1
    else:
        missing_vdl.append(name)
counts["vendor_dlkm"] = ok

# vendor_ramdisk: may duplicate a module already in system_dlkm/vendor_dlkm.
ok = 0
missing_vrd = []
for name in dict.fromkeys(mapping.get("vendor_ramdisk", [])):
    if name in placed:
        src = placed[name]
    elif name in files:
        src = files[name]
    else:
        missing_vrd.append(name)
        continue
    shutil.copy2(src, out / "vendor_ramdisk" / name)
    placed.setdefault(name, out / "vendor_ramdisk" / name)
    ok += 1
counts["vendor_ramdisk"] = ok

# Everything not listed for a ROM partition goes to misc.
listed = set(mapping.get("system_dlkm", [])) | set(mapping.get("vendor_dlkm", [])) | set(mapping.get("vendor_ramdisk", []))
ok = 0
for name, path in files.items():
    if name not in listed:
        shutil.copy2(path, out / "misc" / name)
        ok += 1
counts["misc"] = ok

print("module classification counts:", " ".join("%s=%d" % (k, v) for k, v in counts.items()))
print("dist total .ko:", len(files))
for label, miss in (("system_dlkm", missing_sys), ("vendor_dlkm", missing_vdl), ("vendor_ramdisk", missing_vrd)):
    if miss:
        print("MISSING %s modules: %s" % (label, " ".join(miss)), file=sys.stderr)
if missing_sys or missing_vdl or missing_vrd:
    sys.exit(1)
PY

# Build info and checksums.
getv() {
    local file="$1" key="$2"
    [ -f "$file" ] || return 0
    sed -n "s/^${key}=//p" "$file" | head -n 1
}

S="$GALE_STATE_DIR"
kernel_release="$(getv "$S/build.env" KERNEL_RELEASE)"
kernel_commit="$(getv "$S/source-info.env" KERNEL_COMMIT)"
manifest_commit="$(getv "$S/source-info.env" MANIFEST_COMMIT)"
device_modules_commit="$(getv "$S/source-info.env" DEVICE_MODULES_COMMIT)"
mediatek_modules_commit="$(getv "$S/source-info.env" MEDIATEK_MODULES_COMMIT)"
build_kernel_commit="$(getv "$S/source-info.env" BUILD_KERNEL_COMMIT)"
mgk_rules_commit="$(getv "$S/source-info.env" MGK_RULES_COMMIT)"
ksu_enabled="$(getv "$S/kernelsu.env" KERNELSU_ENABLED)"
ksu_req="$(getv "$S/kernelsu.env" KERNELSU_REVISION_REQUESTED)"
ksu_commit="$(getv "$S/kernelsu.env" KERNELSU_COMMIT)"
ksu_tag="$(getv "$S/kernelsu.env" KERNELSU_TAG)"
ksu_version="$(getv "$S/kernelsu.env" KERNELSU_VERSION)"
encore_enabled="$(getv "$S/encore.env" ENCORE_FAS_ENABLED)"
encore_commit="$(getv "$S/encore.env" ENCORE_FAS_COMMIT)"
encore_tag="$(getv "$S/encore.env" ENCORE_FAS_TAG)"
kallrecon_commit="$(getv "$S/encore.env" KALLRECON_COMMIT)"
kallrecon_url="$(getv "$S/encore.env" KALLRECON_URL)"
zram_profile="$(getv "$S/zram.env" ZRAM_PROFILE)"
zram_comp="$(getv "$S/zram.env" ZRAM_DEFAULT_COMPRESSOR)"
zram_size="$(getv "$S/zram.env" ZRAM_RECOMMENDED_DISKSIZE_MIB)"
ssg_enabled="$(getv "$S/ssg.env" SSG_ENABLED)"
bypass_version="$(getv "$S/bypass.env" ENABLE_VERSION_BYPASS)"
bypass_abi="$(getv "$S/bypass.env" ENABLE_ABI_BYPASS)"
bypass_prot="$(getv "$S/bypass.env" ENABLE_PROTECTED_MODULES_BYPASS)"
frag_sha="$(cat "$S/fragment.sha256" 2>/dev/null || echo unknown)"
build_ts="$(getv "$S/build.env" BUILD_TIMESTAMP_UTC)"
build_mode="$(getv "$S/build.env" BUILD_MODE)"
build_variant="$(getv "$S/build.env" BUILD_VARIANT)"
clang_version="$(getv "$S/build.env" CLANG_VERSION)"
bazel_version="$(getv "$S/build.env" BAZEL_VERSION)"
run_id="$(getv "$S/build.env" GALE_RUN_ID)"
repo_slug="$(getv "$S/build.env" GALE_REPO)"
git_sha="$(getv "$S/build.env" GALE_GIT_SHA)"
manifest_url="$(getv "$S/source-info.env" MANIFEST_URL)"
manifest_branch="$(getv "$S/source-info.env" MANIFEST_BRANCH)"

cat > "$SRC/build-info.txt" <<EOF
GaleAether build info
=====================
GALE_KERNEL_NAME=GaleAether
GALE_DEVICE=gale (Redmi 13C / POCO C65, MT6768/MT6769, arm64)
KERNEL_VERSION=$KERNEL_VERSION
KERNEL_RELEASE=$kernel_release
KERNEL_TREE=$KERNEL_TREE
KERNEL_LOCALVERSION=-GaleAether
BUILD_TIMESTAMP_UTC=$build_ts
BUILD_MODE=$build_mode
BUILD_VARIANT=$build_variant
GALE_RUN_ID=$run_id
GALE_REPO=$repo_slug
GALE_GIT_SHA=$git_sha
MANIFEST_URL=$manifest_url
MANIFEST_BRANCH=$manifest_branch
MANIFEST_COMMIT=$manifest_commit
KERNEL_COMMIT=$kernel_commit
DEVICE_MODULES_COMMIT=$device_modules_commit
MEDIATEK_MODULES_COMMIT=$mediatek_modules_commit
BUILD_KERNEL_COMMIT=$build_kernel_commit
MGK_RULES_COMMIT=$mgk_rules_commit
KERNELSU_ENABLED=${ksu_enabled:-0}
KERNELSU_REVISION_REQUESTED=$ksu_req
KERNELSU_TAG=$ksu_tag
KERNELSU_COMMIT=$ksu_commit
KERNELSU_VERSION=$ksu_version
SSG_ENABLED=${ssg_enabled:-0}
ENCORE_FAS_ENABLED=${encore_enabled:-0}
ENCORE_FAS_TAG=$encore_tag
ENCORE_FAS_COMMIT=$encore_commit
KALLRECON_URL=$kallrecon_url
KALLRECON_COMMIT=$kallrecon_commit
ENABLE_VERSION_BYPASS=${bypass_version:-0}
ENABLE_ABI_BYPASS=${bypass_abi:-0}
ENABLE_PROTECTED_MODULES_BYPASS=${bypass_prot:-0}
ZRAM_PROFILE=$zram_profile
ZRAM_DEFAULT_COMPRESSOR=$zram_comp
ZRAM_RECOMMENDED_DISKSIZE_MIB=$zram_size
ZRAM_WRITEBACK=disabled
ZRAM_MULTI_COMP=gki_default
MEMORY_TUNING=ZRAM=m/ZSMALLOC=m, writeback off, zswap off, MGLRU, PSI, MEMCG, swap; no kernel LMK; no OOM score changes
CPU_THERMAL=untouched: no forced max frequency, thermal protections preserved, no undervolt/overclock
DROIDSPACE=cgroups(namespaces,seccomp,overlayfs,cgroup_pids,sysvipc,posix_mqueue)+netfilter/bridge/ip_nf_nat/ip6_nf_nat/tun/veth
KERNEL_CONFIG_FRAGMENT_SHA256=$frag_sha
TOOLCHAIN_CLANG=$clang_version
TOOLCHAIN_BAZEL=$bazel_version
EOF

# Kernel-only AnyKernel3 ZIP (flashes Image.gz only; no modules/partitions).
"$GALE_PROJECT_ROOT/scripts/package_anykernel.sh"

(
    cd "$SRC"
    find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort | xargs sha256sum > SHA256SUMS
    sha256sum -c SHA256SUMS >/dev/null
)

anykernel_zip="$(find "$SRC" -maxdepth 1 -type f -name '*-AnyKernel3.zip' -print | LC_ALL=C sort | head -n 1)"
[ -n "$anykernel_zip" ] && [ -s "$anykernel_zip" ] || die "Missing/empty AnyKernel3 ZIP in $SRC"
anykernel_zip_name="$(basename "$anykernel_zip")"

# Final layout validation: only the required generated artifacts.
for f in Image.gz dtbo.img kernel-uapi-headers.tar.gz build-info.txt SHA256SUMS "$anykernel_zip_name" "$anykernel_zip_name.sha256"; do
    [ -s "$SRC/$f" ] || die "Missing/empty artifact: $SRC/$f"
done
[ -d "$SRC/dtb" ] && [ -n "$(ls -A "$SRC/dtb")" ] || die "dtb/ is empty"
[ -d "$SRC/modules" ] && [ -n "$(ls -A "$SRC/modules")" ] || die "modules/ is empty"

# Metadata consistency checks.
[ "$kernel_release" != "unknown" ] || die "KERNEL_RELEASE missing in build.env"
case "$kernel_release" in
    *GaleAether*) : ;;
    *) die "KERNEL_RELEASE '$kernel_release' does not contain GaleAether" ;;
esac
if is_on "${ENABLE_KERNELSU:-1}"; then
    [ "${ksu_enabled:-0}" = "1" ] || die "KernelSU was enabled for build but state says disabled"
else
    [ "${ksu_enabled:-0}" != "1" ] || die "KernelSU was disabled for build but state says enabled"
fi

{
    echo "artifact_dir=$SRC"
    echo "image_gz_bytes=$(stat -c %s "$SRC/Image.gz")"
    echo "dtbo_img_bytes=$(stat -c %s "$SRC/dtbo.img")"
    echo "modules_count=$(find "$SRC/modules" -type f -name '*.ko' | wc -l | tr -d ' ')"
    echo "dtb_files=$(find "$SRC/dtb" -maxdepth 1 -type f | wc -l | tr -d ' ')"
    echo "artifact_files=$(find "$SRC" -type f | wc -l | tr -d ' ')"
    echo "anykernel_zip=$anykernel_zip_name"
    echo "anykernel_zip_bytes=$(stat -c %s "$anykernel_zip")"
    echo "anykernel_zip_sha256=$(sha256sum "$anykernel_zip" | cut -d' ' -f1)"
} > "$S/artifact-summary.txt"

log "Artifacts packaged in $SRC"
cat "$S/artifact-summary.txt"
echo "--- SHA256SUMS (top-level) ---"
grep -E '  (Image\.gz|dtbo\.img|kernel-uapi-headers\.tar\.gz|build-info\.txt|.*AnyKernel3\.zip)$' "$SRC/SHA256SUMS" || true
