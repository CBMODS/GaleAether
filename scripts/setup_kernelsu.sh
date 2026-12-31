#!/usr/bin/env bash
# Integrate KernelSU Next into kernel-6.6 using the same layout as the
# official kernel/setup.sh (clone, checkout pinned revision, symlink
# drivers/kernelsu, add Makefile/Kconfig entries).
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

KSU_URL="https://github.com/KernelSU-Next/KernelSU-Next.git"
KSU_DIR="$KERNEL_SRC/KernelSU-Next"
DRIVER_DIR="$KERNEL_SRC/drivers"
FRAG="$GALE_STATE_DIR/fragments/kernelsu.fragment"

cleanup_integration() {
    if [ -L "$DRIVER_DIR/kernelsu" ]; then
        rm -f "$DRIVER_DIR/kernelsu"
    fi
    if [ -f "$DRIVER_DIR/Makefile" ]; then
        sed -i '\|^obj-$(CONFIG_KSU) += kernelsu/$|d' "$DRIVER_DIR/Makefile"
    fi
    if [ -f "$DRIVER_DIR/Kconfig" ]; then
        sed -i '\|^source "drivers/kernelsu/Kconfig"$|d' "$DRIVER_DIR/Kconfig"
    fi
}

if ! is_on "$ENABLE_KERNELSU"; then
    log "ENABLE_KERNELSU=0: skipping KernelSU Next"
    rm -f "$FRAG"
    cleanup_integration
    cat > "$GALE_STATE_DIR/kernelsu.env" <<EOF
KERNELSU_ENABLED=0
KERNELSU_REVISION_REQUESTED=${KERNELSU_REVISION:-}
EOF
    exit 0
fi

require_file "$DRIVER_DIR/Makefile"
require_file "$DRIVER_DIR/Kconfig"

if [ ! -d "$KSU_DIR/.git" ]; then
    log "Cloning KernelSU-Next into $KSU_DIR"
    rm -rf "$KSU_DIR"
    git clone "$KSU_URL" "$KSU_DIR"
else
    log "Using existing KernelSU-Next clone at $KSU_DIR"
fi

log "Fetching KernelSU-Next tags/objects"
git -C "$KSU_DIR" fetch --tags --force origin

rev="${KERNELSU_REVISION:-}"
if [ -z "$rev" ]; then
    rev="$(git -C "$KSU_DIR" describe --abbrev=0 --tags 2>/dev/null || true)"
fi
[ -n "$rev" ] || rev="HEAD"

commit="$(git -C "$KSU_DIR" rev-parse --verify "${rev}^{commit}" 2>/dev/null || true)"
if [ -z "$commit" ]; then
    git -C "$KSU_DIR" fetch origin "$rev" || die "Cannot fetch KernelSU-Next revision '$rev'"
    commit="$(git -C "$KSU_DIR" rev-parse FETCH_HEAD)"
fi
[ -n "$commit" ] || die "Cannot resolve KernelSU-Next revision '$rev'"

git -C "$KSU_DIR" checkout --force --detach "$commit"
if [ -f "$KSU_DIR/.git/shallow" ]; then
    git -C "$KSU_DIR" fetch --unshallow || warn "KernelSU-Next remains shallow; KSU version may be inaccurate"
fi

require_file "$KSU_DIR/kernel/Kbuild"
require_file "$KSU_DIR/kernel/Kconfig"

# Official integration layout: drivers/kernelsu -> ../KernelSU-Next/kernel
ln -sfn "../KernelSU-Next/kernel" "$DRIVER_DIR/kernelsu"
[ -f "$DRIVER_DIR/kernelsu/Kbuild" ] || die "drivers/kernelsu symlink is broken"

if ! grep -Fqx 'obj-$(CONFIG_KSU) += kernelsu/' "$DRIVER_DIR/Makefile"; then
    printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$DRIVER_DIR/Makefile"
    log "Added kernelsu entry to drivers/Makefile"
fi
if ! grep -Fqx 'source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig"; then
    sed -i '/^endmenu$/i source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig"
    log "Added kernelsu Kconfig source to drivers/Kconfig"
fi
grep -Fqx 'obj-$(CONFIG_KSU) += kernelsu/' "$DRIVER_DIR/Makefile" || die "drivers/Makefile integration failed"
grep -Fqx 'source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig" || die "drivers/Kconfig integration failed"

# Kconfig requires KPROBES && EXT4_FS; both are enabled in GKI 6.6.
ksu_debug=0
if [ "${BUILD_MODE:-release}" = "debug" ]; then
    ksu_debug=1
fi
{
    echo "CONFIG_KSU=y"
    if [ "$ksu_debug" = "1" ]; then
        echo "CONFIG_KSU_DEBUG=y"
    fi
} > "$FRAG"

ksu_tag="$(git -C "$KSU_DIR" describe --tags --exact-match HEAD 2>/dev/null || true)"
[ -n "$ksu_tag" ] || ksu_tag="$(git -C "$KSU_DIR" describe --tags --abbrev=0 HEAD 2>/dev/null || echo none)"
ksu_count="$(git -C "$KSU_DIR" rev-list --count HEAD 2>/dev/null || echo 0)"
ksu_version=$((30000 + ksu_count))

# Kleaf/Bazel materializes drivers/kernelsu as a plain directory inside the
# sandbox, so KernelSU's own Kbuild git detection falls back to version 1 /
# v0.0.1. Inject the exact pinned values so the built kernel reports the real
# KSU version metadata (idempotent; marked block is replaced on reruns).
python3 - "$KSU_DIR/kernel/Kbuild" "$ksu_count" "$ksu_tag" <<'PY'
import re
import sys
from pathlib import Path

kbuild = Path(sys.argv[1])
count, tag = sys.argv[2], sys.argv[3]
text = kbuild.read_text(encoding='utf-8')
marker = 'GaleAether: deterministic KernelSU version'
begin = '# >>> ' + marker + ' >>>'
end = '# <<< ' + marker + ' <<<'
text = re.sub(
    re.escape(begin) + r'.*?' + re.escape(end) + r'\n?',
    '',
    text,
    flags=re.S,
)
anchor = '# Calculate version if git version is available'
if anchor not in text:
    sys.exit('KernelSU Kbuild anchor not found: ' + anchor)
block = (
    begin + '\n'
    '# Kleaf sandbox strips .git; pin version/tag from the checked-out clone.\n'
    'KSU_GIT_VERSION := ' + count + '\n'
    'KSU_GIT_TAG := ' + tag + '\n'
    'KSU_GIT_VERSION_VALID := 1\n'
    + end + '\n'
)
text = text.replace(anchor, block + anchor, 1)
kbuild.write_text(text, encoding='utf-8')
PY
grep -q '^KSU_GIT_VERSION_VALID := 1$' "$KSU_DIR/kernel/Kbuild" || die "Failed to pin KernelSU version in Kbuild"

cat > "$GALE_STATE_DIR/kernelsu.env" <<EOF
KERNELSU_ENABLED=1
KERNELSU_REVISION_REQUESTED=$rev
KERNELSU_COMMIT=$commit
KERNELSU_TAG=$ksu_tag
KERNELSU_GIT_COUNT=$ksu_count
KERNELSU_VERSION=$ksu_version
KERNELSU_DEBUG=$ksu_debug
EOF

log "KernelSU-Next ready: revision=$rev commit=$commit tag=$ksu_tag version=$ksu_version"
