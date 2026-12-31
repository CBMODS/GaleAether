#!/usr/bin/env bash
# Memory-specific validation for GaleAether 4 GB profile.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

ensure_state

CFG="${CONFIG_FILE:-}"
if [ -z "$CFG" ] || [ ! -f "$CFG" ]; then
    for c in \
        "$KERNEL_WORKDIR/out/$DEVICE/dist/.config" \
        "$KERNEL_WORKDIR/out/dist/$DEVICE_MODULES_DIR/${DEVICE}.user/.config"; do
        if [ -f "$c" ]; then CFG="$c"; break; fi
    done
fi
[ -n "$CFG" ] && [ -f "$CFG" ] || die "Final kernel .config not found"

fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }
check() {
    local name="$1" want="$2"
    if grep -qx "CONFIG_${name}=${want}" "$CFG"; then
        return 0
    fi
    fail "CONFIG_${name}=${want} missing"
}
not_enabled() {
    local name="$1"
    if grep -qE "^CONFIG_${name}=[ym]$" "$CFG"; then
        fail "CONFIG_${name} must be disabled"
    fi
}

check SWAP y
check PSI y
check MEMCG y
check LRU_GEN y
check LRU_GEN_ENABLED y
check COMPACTION y
check ZRAM m
check ZSMALLOC m
not_enabled ZRAM_WRITEBACK
not_enabled ZSWAP

profile="${ZRAM_PROFILE:-balanced}"
case "$profile" in
    balanced|performance) comp="lz4"; sym="ZRAM_DEF_COMP_LZ4"; size=3072 ;;
    battery) comp="zstd"; sym="ZRAM_DEF_COMP_ZSTD"; size=2048 ;;
    *) die "Unknown ZRAM_PROFILE='$profile'" ;;
esac
[ "$profile" = "performance" ] && size=4096
check "$sym" y
if ! grep -qx "CONFIG_ZRAM_DEF_COMP=\"${comp}\"" "$CFG"; then
    fail "CONFIG_ZRAM_DEF_COMP=\"${comp}\" missing"
fi
check CRYPTO_LZ4 y
[ "$comp" = "zstd" ] && check CRYPTO_ZSTD y

# No kernel LMK in addition to Android lmkd.
if grep -qE '^CONFIG_(ANDROID_)?LOW_MEMORY_KILLER=[ym]$' "$CFG"; then
    fail "Kernel low memory killer enabled; duplicate with lmkd"
fi

ksm_state="$(grep -E '^CONFIG_KSM=' "$CFG" || echo 'CONFIG_KSM not set (off)')"
ksm_run="$(grep -E '^# CONFIG_KSM is not set$' "$CFG" || true)"

{
    echo "memory_profile=$profile"
    echo "zram_compressor=$comp"
    echo "zram_recommended_disksize_mib=$size"
    echo "zram_writeback=disabled"
    echo "zswap=disabled"
    echo "mglru=lru_gen+y&lru_gen_enabled=y"
    echo "psi=y"
    echo "memcg=y"
    echo "ksm=$ksm_state"
    echo "kernel_lmk=disabled"
    echo "oom_score_policy=untouched"
} > "$GALE_STATE_DIR/memory-validation.txt"

if [ "$fails" -gt 0 ]; then
    echo "Memory validation FAILED: $fails failure(s)" >&2
    exit 1
fi

log "Memory validation PASSED: profile=$profile compressor=$comp recommended_disksize=${size}MiB"
log "ZRAM writeback=disabled, MGLRU=y, PSI=y, MEMCG=y, no kernel LMK; ${ksm_state}"
