#!/usr/bin/env bash
# GaleAether kernel build entry point.
# Orchestrates the full MGK (MediaTek GKI) build for Redmi 13C / POCO C65
# (gale, MT6768/MT6769) on the halcyonlv 17.0 manifest workspace.
#
# All configuration comes from config/build.env + environment overrides.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$SCRIPT_DIR}"
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT

. "$GALE_PROJECT_ROOT/scripts/common.sh"

# Normalize feature switches early so logs and child scripts agree.
export ENABLE_KERNELSU="$(normalize_bool "${ENABLE_KERNELSU:-1}")"
export ENABLE_SSG="$(normalize_bool "${ENABLE_SSG:-1}")"
export ENABLE_ENCORE_FAS="$(normalize_bool "${ENABLE_ENCORE_FAS:-0}")"
export ENABLE_VERSION_BYPASS="$(normalize_bool "${ENABLE_VERSION_BYPASS:-0}")"
export ENABLE_ABI_BYPASS="$(normalize_bool "${ENABLE_ABI_BYPASS:-0}")"
export ENABLE_PROTECTED_MODULES_BYPASS="$(normalize_bool "${ENABLE_PROTECTED_MODULES_BYPASS:-0}")"
export ZRAM_PROFILE="${ZRAM_PROFILE:-balanced}"
export BUILD_MODE="${BUILD_MODE:-release}"

case "$ZRAM_PROFILE" in
    balanced|performance|battery) ;;
    *) die "Invalid ZRAM_PROFILE '$ZRAM_PROFILE' (balanced|performance|battery)" ;;
esac
case "$BUILD_MODE" in
    release|debug) ;;
    *) die "Invalid BUILD_MODE '$BUILD_MODE' (release|debug)" ;;
esac

mkdir -p "$GALE_STATE_DIR" "$GALE_LOG_DIR" "$GALE_PROJECT_ROOT/out"

START_TS="$(date +%s)"

banner() {
    echo
    echo "======================================================================"
    echo "==> $*"
    echo "======================================================================"
}

banner "GaleAether kernel build"
echo "project_root=$GALE_PROJECT_ROOT"
echo "kernel_workdir=$KERNEL_WORKDIR"
echo "manifest=$MANIFEST_URL branch=$MANIFEST_BRANCH"
echo "kernel_version=$KERNEL_VERSION device=$DEVICE mode=$BUILD_MODE"
echo "kernelsu=$ENABLE_KERNELSU rev=$KERNELSU_REVISION"
echo "ssg=$ENABLE_SSG encore_fas=$ENABLE_ENCORE_FAS (rev=$ENCORE_FAS_REVISION)"
echo "bypass: version=$ENABLE_VERSION_BYPASS abi=$ENABLE_ABI_BYPASS protected_modules=$ENABLE_PROTECTED_MODULES_BYPASS"
echo "zram_profile=$ZRAM_PROFILE"
echo "git_sha=${GITHUB_SHA:-local} run_id=${GITHUB_RUN_ID:-local}"

banner "Phase 1/11: repo init + sync (halcyonlv gale 17.0 manifest)"
"$SCRIPT_DIR/scripts/kernel_setup.sh" init

banner "Phase 2/11: Gale identity patches + SSG patch"
"$SCRIPT_DIR/scripts/apply_patches.sh"

banner "Phase 3/11: KernelSU Next integration"
"$SCRIPT_DIR/scripts/setup_kernelsu.sh"

banner "Phase 4/11: Encore FAS integration (optional)"
"$SCRIPT_DIR/scripts/setup_encore.sh"

banner "Phase 5/11: ZRAM / memory profile"
"$SCRIPT_DIR/scripts/configure_zram.sh"

banner "Phase 6/11: GKI bypass switches"
"$SCRIPT_DIR/scripts/kernel_setup.sh" bypass

banner "Phase 7/11: MGK defconfig fragment wiring"
"$SCRIPT_DIR/scripts/kernel_setup.sh" configure

banner "Phase 8/11: dirty-flag cleanup"
"$SCRIPT_DIR/scripts/kernel_setup.sh" clean_dirty

banner "Phase 9/11: kernel build (MGK mgk_64_k66)"
"$SCRIPT_DIR/scripts/build_kernel.sh"

banner "Phase 10/11: config + memory validation"
"$SCRIPT_DIR/scripts/validate_config.sh"
"$SCRIPT_DIR/scripts/validate_memory.sh"

banner "Phase 11/11: artifact packaging + SHA256SUMS"
"$SCRIPT_DIR/scripts/package_artifacts.sh"

END_TS="$(date +%s)"
banner "GaleAether build complete in $((END_TS - START_TS))s"
echo "artifacts=$GALE_ARTIFACT_DIR"
echo "state=$GALE_STATE_DIR"
echo "logs=$GALE_LOG_DIR"
