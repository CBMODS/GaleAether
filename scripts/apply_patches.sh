#!/usr/bin/env bash
# Apply Gale identity patches and optional SSG patch; generate SSG fragment.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

KERNEL_SRC="$KERNEL_WORKDIR/$KERNEL_TREE"
require_dir "$KERNEL_SRC"
ensure_state

apply_patch() {
    local patch="$1"
    [ -f "$patch" ] || die "Patch not found: $patch"
    if git -C "$KERNEL_SRC" apply --reverse --check "$patch" >/dev/null 2>&1; then
        log "Already applied: $(basename "$patch")"
        return 0
    fi
    if ! git -C "$KERNEL_SRC" apply --check "$patch" >/dev/null 2>&1; then
        echo "ERROR: patch does not apply cleanly: $patch" >&2
        git -C "$KERNEL_SRC" apply --check "$patch" >&2 || true
        exit 1
    fi
    git -C "$KERNEL_SRC" apply "$patch"
    log "Applied: $(basename "$patch")"
}

log "Applying Gale patches"
shopt -s nullglob
for p in "$GALE_PROJECT_ROOT"/patches/gale/*.patch; do
    # disable_check_defconfig.patch targets AOSP GKI build.config.gki, which is
    # not used by the MGK Kleaf build config. Skip it when absent.
    if grep -q '^+++ b/build.config.gki' "$p" && [ ! -f "$KERNEL_SRC/build.config.gki" ]; then
        log "Skipping $(basename "$p"): no build.config.gki in MGK kernel tree"
        continue
    fi
    apply_patch "$p"
done

# Kernel identity must be present in gki_defconfig after patches.
grep -q '^CONFIG_LOCALVERSION="-GaleAether"' "$KERNEL_SRC/arch/arm64/configs/gki_defconfig" \
    || warn "gki_defconfig does not carry CONFIG_LOCALVERSION=-GaleAether; fragment still enforces it"

ssg_frag="$GALE_STATE_DIR/fragments/ssg.fragment"
if is_on "$ENABLE_SSG"; then
    log "Applying SSG patchset"
    ssg_patches=("$GALE_PROJECT_ROOT"/patches/ssg/*.patch)
    [ "${#ssg_patches[@]}" -gt 0 ] || die "No SSG patches found in patches/ssg"
    for p in "${ssg_patches[@]}"; do
        apply_patch "$p"
    done
    grep -q '^config MQ_IOSCHED_SSG' "$KERNEL_SRC/block/Kconfig.iosched" \
        || die "SSG patch did not add MQ_IOSCHED_SSG to block/Kconfig.iosched"
    grep -q '^config MQ_IOSCHED_SSG_CGROUP' "$KERNEL_SRC/block/Kconfig.iosched" \
        || die "SSG patch did not add MQ_IOSCHED_SSG_CGROUP to block/Kconfig.iosched"
    cat > "$ssg_frag" <<'EOF'
CONFIG_BLK_CGROUP=y
CONFIG_MQ_IOSCHED_SSG=y
CONFIG_MQ_IOSCHED_SSG_CGROUP=y
EOF
    echo "SSG_ENABLED=1" > "$GALE_STATE_DIR/ssg.env"
    echo "SSG_PATCH=$(basename "${ssg_patches[0]}")" >> "$GALE_STATE_DIR/ssg.env"
else
    log "ENABLE_SSG=0: SSG not applied/enabled"
    rm -f "$ssg_frag"
    echo "SSG_ENABLED=0" > "$GALE_STATE_DIR/ssg.env"
fi

log "Patch step complete"
