#!/usr/bin/env bash
# Generate ZRAM/memory config fragment for the selected ZRAM_PROFILE.
# Note: ZRAM disksize is a userspace policy (ROM init / optional
# scripts/zram_profile.sh); the kernel Kconfig only selects compressor/ZRAM
# support. Profiles encode the recommended disksize for 4 GB gale hardware.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

ensure_state
FRAG="$GALE_STATE_DIR/fragments/zram.fragment"

profile="${ZRAM_PROFILE:-balanced}"
case "$profile" in
    balanced)
        size_mib=3072
        compressor="lz4"
        choice_symbol="ZRAM_DEF_COMP_LZ4"
        ;;
    performance)
        size_mib=4096
        compressor="lz4"
        choice_symbol="ZRAM_DEF_COMP_LZ4"
        ;;
    battery)
        size_mib=2048
        compressor="zstd"
        choice_symbol="ZRAM_DEF_COMP_ZSTD"
        ;;
    *)
        die "Unknown ZRAM_PROFILE='$profile' (expected balanced|performance|battery)"
        ;;
esac

cat > "$FRAG" <<'EOF'
CONFIG_ZRAM=m
CONFIG_ZSMALLOC=m
# CONFIG_ZRAM_WRITEBACK is not set
# CONFIG_ZSWAP is not set
CONFIG_PSI=y
CONFIG_MEMCG=y
CONFIG_LRU_GEN=y
CONFIG_LRU_GEN_ENABLED=y
CONFIG_SWAP=y
CONFIG_CRYPTO_LZ4=y
CONFIG_CRYPTO_ZSTD=y
EOF

# Kconfig choice for the default zram compressor.
for sym in ZRAM_DEF_COMP_LZORLE ZRAM_DEF_COMP_ZSTD ZRAM_DEF_COMP_LZ4 ZRAM_DEF_COMP_LZO ZRAM_DEF_COMP_LZ4HC ZRAM_DEF_COMP_842; do
    if [ "$sym" = "$choice_symbol" ]; then
        echo "CONFIG_${sym}=y" >> "$FRAG"
    else
        echo "# CONFIG_${sym} is not set" >> "$FRAG"
    fi
done

cat > "$GALE_STATE_DIR/zram.env" <<EOF
ZRAM_PROFILE=$profile
ZRAM_DEFAULT_COMPRESSOR=$compressor
ZRAM_RECOMMENDED_DISKSIZE_MIB=$size_mib
ZRAM_RECOMMENDED_DISKSIZE_GB=$((size_mib / 1024))
ZRAM_WRITEBACK=disabled
ZRAM_MULTI_COMP=gki_default
ZRAM_DISKSIZE_NOTE=userspace_sets_disksize;kernel_config_selects_compressor_only
EOF

log "ZRAM profile=$profile compressor=$compressor recommended_disksize=${size_mib}MiB writeback=disabled"
log "Generated $FRAG"
