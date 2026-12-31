#!/usr/bin/env bash
# OPTIONAL on-device helper (not run by CI). Applies a ZRAM profile size and
# compressor on a rooted gale device. Current swapon on zram0 is swapped off
# and replaced. Use only if you understand the impact on running apps.
set -euo pipefail

profile="${1:-balanced}"
case "$profile" in
    balanced) size_mib=3072; algo="lz4" ;;
    performance) size_mib=4096; algo="lz4" ;;
    battery) size_mib=2048; algo="zstd" ;;
    *) echo "Usage: $0 {balanced|performance|battery}" >&2; exit 1 ;;
esac

[ "$(id -u)" = "0" ] || { echo "ERROR: run as root" >&2; exit 1; }

DEV="${ZRAM_DEV:-/dev/block/zram0}"
[ -b "$DEV" ] || DEV="/dev/zram0"
[ -b "$DEV" ] || { echo "ERROR: zram block device not found" >&2; exit 1; }
SYS="/sys/block/$(basename "$DEV")"

swapoff "$DEV" 2>/dev/null || true
echo 1 > "$SYS/reset" 2>/dev/null || true
echo "$algo" > "$SYS/comp_algorithm"
echo $((size_mib * 1024 * 1024)) > "$SYS/disksize"
mkswap "$DEV"
swapon "$DEV"
echo "Applied profile=$profile dev=$DEV size=${size_mib}MiB algo=$algo"
