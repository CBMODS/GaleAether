#!/usr/bin/env bash
# Validate final built .config against GaleAether requirements.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

ensure_state

locate_config() {
    local c
    if [ -n "${CONFIG_FILE:-}" ] && [ -f "$CONFIG_FILE" ]; then echo "$CONFIG_FILE"; return 0; fi
    for c in \
        "$KERNEL_WORKDIR/out/$DEVICE/dist/.config" \
        "$KERNEL_WORKDIR/out/dist/$DEVICE_MODULES_DIR/${DEVICE}.user/.config" \
        "$KERNEL_WORKDIR/out/$DEVICE/dist/kernel_device_modules-6.6/${DEVICE}.user/.config"; do
        if [ -f "$c" ]; then echo "$c"; return 0; fi
    done
    return 1
}

CFG="$(locate_config)" || die "Final kernel .config not found. Build first (looked under $KERNEL_WORKDIR/out)."
log "Validating kernel config: $CFG"

fails=0
passes=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }
pass() { passes=$((passes + 1)); }

req() { # name expected
    local name="$1" want="${2:-y}"
    if grep -qx "CONFIG_${name}=${want}" "$CFG"; then pass; else fail "CONFIG_${name}=${want} missing"; fi
}
req_str() { # name quoted-string
    local name="$1" want="$2"
    if grep -qx "CONFIG_${name}=${want}" "$CFG"; then pass; else fail "CONFIG_${name}=${want} missing"; fi
}
req_enabled() { # accepts =y or =m
    local name="$1"
    if grep -qE "^CONFIG_${name}=[ym]$" "$CFG"; then pass; else fail "CONFIG_${name} not enabled (y/m)"; fi
}
forbid() { # must not be y or m
    local name="$1"
    if grep -qE "^CONFIG_${name}=[ym]$" "$CFG"; then fail "CONFIG_${name} must be disabled"; else pass; fi
}
forbid_line() { # must explicitly be "# CONFIG_X is not set"
    local name="$1"
    if grep -qx "# CONFIG_${name} is not set" "$CFG"; then pass; else fail "# CONFIG_${name} is not set line missing"; fi
}

# Identity / core
req_str LOCALVERSION '"-GaleAether"'
req_enabled MODULES
req_enabled KPROBES
req_enabled EXT4_FS
req_enabled CPU_FREQ
req_enabled THERMAL

# Memory / ZRAM
req SWAP y
req PSI y
req MEMCG y
req LRU_GEN y
req LRU_GEN_ENABLED y
req COMPACTION y
req ZRAM m
req ZSMALLOC m
forbid ZRAM_WRITEBACK
forbid_line ZRAM_WRITEBACK
forbid ZSWAP
req CRYPTO_LZ4 y
req CRYPTO_ZSTD y

profile="${ZRAM_PROFILE:-balanced}"
case "$profile" in
    balanced|performance) comp="lz4"; sym="ZRAM_DEF_COMP_LZ4" ;;
    battery) comp="zstd"; sym="ZRAM_DEF_COMP_ZSTD" ;;
    *) die "Unknown ZRAM_PROFILE='$profile'" ;;
esac
req "$sym" y
req_str ZRAM_DEF_COMP "\"${comp}\""
if [ "$comp" = "zstd" ]; then req CRYPTO_ZSTD y; else req CRYPTO_LZ4 y; fi

# DroidSpace / container primitives
for n in CGROUPS MEMCG CPUSETS CGROUP_PIDS CGROUP_DEVICE BLK_CGROUP \
         NAMESPACES UTS_NS TIME_NS USER_NS PID_NS NET_NS IPC_NS \
         SYSVIPC POSIX_MQUEUE SECCOMP SECCOMP_FILTER OVERLAY_FS; do
    req "$n" y
done

# Networking / tethering
for n in NETFILTER NF_CONNTRACK IP_NF_IPTABLES IP_NF_NAT IP_NF_TARGET_MASQUERADE \
         IPV6 IPV6_MULTIPLE_TABLES IP6_NF_IPTABLES IP6_NF_NAT BRIDGE VETH TUN; do
    req "$n" y
done

# Optional components
if is_on "$ENABLE_KERNELSU"; then
    req KSU y
else
    forbid KSU
fi

if is_on "$ENABLE_SSG"; then
    req MQ_IOSCHED_SSG y
    req MQ_IOSCHED_SSG_CGROUP y
    req BLK_CGROUP y
else
    forbid MQ_IOSCHED_SSG
    forbid MQ_IOSCHED_SSG_CGROUP
fi

if is_on "$ENABLE_ENCORE_FAS"; then
    req ENCORE_FAS y
    req UPROBES y
    req UPROBE_EVENTS y
else
    forbid ENCORE_FAS
fi

# Report key lines
{
    echo "config_file=$CFG"
    echo "passes=$passes"
    echo "failures=$fails"
    grep -E '^CONFIG_(LOCALVERSION|ZRAM|ZRAM_WRITEBACK|ZSWAP|ZRAM_DEF_COMP|ZSMALLOC|PSI|MEMCG|LRU_GEN|SWAP|KSU|MQ_IOSCHED_SSG|ENCORE_FAS|UPROBES|SECCOMP|PID_NS|USER_NS|NET_NS|SYSVIPC|POSIX_MQUEUE|CGROUP_PIDS|OVERLAY_FS|IP_NF_NAT|IP6_NF_NAT|BRIDGE|VETH|TUN)=' "$CFG" || true
} > "$GALE_STATE_DIR/config-validation.txt"

if [ "$fails" -gt 0 ]; then
    echo "Config validation FAILED: $fails failure(s), $passes pass(es)" >&2
    exit 1
fi
log "Config validation PASSED ($passes checks): $CFG"
