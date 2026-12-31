#!/usr/bin/env bash
# Build GaleAether using the MGK (MediaTek GKI Kleaf) target.
# Reference command (AOSP GKI-only layout, not present in gale 17.0 manifest):
#   tools/bazel run --config=fast //common:kernel_aarch64_dist -- --destdir=out/dist
# In the gale 17.0 manifest the kernel tree is kernel-6.6 and the build entry
# point is ./build_mgk_64_k66.sh (wraps //kernel_device_modules-6.6 targets).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

ensure_state
require_dir "$KERNEL_WORKDIR"
require_file "$KERNEL_WORKDIR/build_mgk_64_k66.sh"

mode="${BUILD_MODE:-release}"
case "$mode" in
    release) export MODE=user; unset DEBUG || true ;;
    debug) export MODE=user; export DEBUG=1 ;; # wrapper hardcodes .user output dirs
    *) die "Unknown BUILD_MODE='$mode' (expected release|debug)" ;;
esac

if [ ! -x "$KERNEL_WORKDIR/build_mgk_64_k66.sh" ]; then
    chmod +x "$KERNEL_WORKDIR/build_mgk_64_k66.sh"
fi
if [ ! -x "$KERNEL_WORKDIR/$DEVICE_MODULES_DIR/build.sh" ]; then
    chmod +x "$KERNEL_WORKDIR/$DEVICE_MODULES_DIR/build.sh"
fi

log "Starting MGK build: mode=$mode MODE=$MODE DEBUG=${DEBUG:-<unset>}"
log "Workspace: $KERNEL_WORKDIR"
logfile="$GALE_LOG_DIR/build.log"
mkdir -p "$GALE_LOG_DIR"

cd "$KERNEL_WORKDIR"
set +e
./build_mgk_64_k66.sh 2>&1 | tee "$logfile"
rc="${PIPESTATUS[0]}"
set -e
if [ "$rc" -ne 0 ]; then
    die "Kernel build failed (exit $rc). See $logfile"
fi

# KernelSU version metadata must come from the pinned clone, not the fallback
# that Kbuild uses when the sandbox hides .git. See setup_kernelsu.sh.
if [ -f "$GALE_STATE_DIR/kernelsu.env" ] && grep -q '^KERNELSU_ENABLED=1$' "$GALE_STATE_DIR/kernelsu.env"; then
    ksu_ver="$(grep '^KERNELSU_VERSION=' "$GALE_STATE_DIR/kernelsu.env" | cut -d= -f2)"
    ksu_tag="$(grep '^KERNELSU_TAG=' "$GALE_STATE_DIR/kernelsu.env" | cut -d= -f2)"
    grep -Fq -- "-- KernelSU-Next version: $ksu_ver" "$logfile" \
        || die "KernelSU-Next version mismatch in build log (expected $ksu_ver)"
    grep -Fq -- "-- KernelSU-Next tag: $ksu_tag" "$logfile" \
        || die "KernelSU-Next tag mismatch in build log (expected $ksu_tag)"
    if grep -Fq -- "-- KernelSU-Next version fallback:" "$logfile"; then
        die "KernelSU-Next built with fallback version metadata"
    fi
    log "KernelSU-Next build metadata verified: version=$ksu_ver tag=$ksu_tag"
fi

DIST="$KERNEL_WORKDIR/out/$DEVICE/dist"
INTERMEDIATE="$KERNEL_WORKDIR/out/dist/$DEVICE_MODULES_DIR"
require_dir "$DIST"

# Copy built .config for validation/packaging metadata.
src_cfg=""
for c in "$INTERMEDIATE/${DEVICE}.user/.config" \
         "$INTERMEDIATE/${DEVICE}_kernel_aarch64.user/.config"; do
    if [ -f "$c" ]; then src_cfg="$c"; break; fi
done
if [ -n "$src_cfg" ]; then
    cp -f "$src_cfg" "$DIST/.config"
    log "Copied built .config from $src_cfg"
else
    warn "Built .config not found under $INTERMEDIATE"
fi

# Kernel release string from vmlinux banner.
release="unknown"
vmlinux="$INTERMEDIATE/${DEVICE}_kernel_aarch64.user/vmlinux"
if [ -f "$vmlinux" ]; then
    release="$(grep -aoE 'Linux version [^ ]+' "$vmlinux" | head -n 1 | sed 's/^Linux version //' || true)"
    [ -n "$release" ] || release="unknown"
fi

clang_version="unknown"
clang_bin="$(ls -d "$KERNEL_WORKDIR"/prebuilts/clang/host/linux-x86/clang-*/bin/clang 2>/dev/null | sort -V | tail -n 1 || true)"
if [ -n "$clang_bin" ] && [ -x "$clang_bin" ]; then
    clang_version="$("$clang_bin" --version 2>/dev/null | head -n 1 || echo unknown)"
fi
bazel_version="unknown"
if [ -f "$logfile" ]; then
    bazel_version="$(grep -m1 -oE 'Bazel [0-9]+\.[0-9]+\.[0-9]+' "$logfile" || echo unknown)"
    [ -n "$bazel_version" ] || bazel_version=unknown
fi

cat > "$GALE_STATE_DIR/build.env" <<EOF
KERNEL_RELEASE=$release
BUILD_TIMESTAMP_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)
BUILD_MODE=$mode
BUILD_VARIANT=$MODE
CLANG_VERSION=$clang_version
BAZEL_VERSION=$bazel_version
GALE_RUN_ID=${GITHUB_RUN_ID:-local}
GALE_REPO=${GITHUB_REPOSITORY:-local}
GALE_GIT_SHA=${GITHUB_SHA:-local}
GALE_GIT_REF=${GITHUB_REF_NAME:-local}
EOF

log "Kernel release: $release"
log "Build artifacts staged at: $DIST"
log "Build state written to $GALE_STATE_DIR/build.env"
