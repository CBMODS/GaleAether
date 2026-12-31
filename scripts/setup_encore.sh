#!/usr/bin/env bash
# Optional Encore FAS integration (default OFF).
# Mirrors the official kernel/tools/setup.sh layout:
#   encore_fas/ at kernel root, drivers/encore_fas -> ../encore_fas/kernel,
#   Makefile/Kconfig entries, plus the required KallRecon submodule.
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

ENCORE_URL="https://github.com/rem01project/encore_fas.git"
SRC_DIR="$KERNEL_SRC/encore_fas"
DRIVER_DIR="$KERNEL_SRC/drivers"
FRAG="$GALE_STATE_DIR/fragments/encore.fragment"

cleanup_integration() {
    if [ -L "$DRIVER_DIR/encore_fas" ]; then
        rm -f "$DRIVER_DIR/encore_fas"
    fi
    if [ -f "$DRIVER_DIR/Makefile" ]; then
        sed -i '\|^obj-$(CONFIG_ENCORE_FAS) += encore_fas/$|d' "$DRIVER_DIR/Makefile"
    fi
    if [ -f "$DRIVER_DIR/Kconfig" ]; then
        sed -i '\|^source "drivers/encore_fas/Kconfig"$|d' "$DRIVER_DIR/Kconfig"
    fi
}

if ! is_on "$ENABLE_ENCORE_FAS"; then
    log "ENABLE_ENCORE_FAS=0: skipping Encore FAS (and KallRecon)"
    rm -f "$FRAG"
    cleanup_integration
    cat > "$GALE_STATE_DIR/encore.env" <<EOF
ENCORE_FAS_ENABLED=0
ENCORE_FAS_REVISION_REQUESTED=${ENCORE_FAS_REVISION:-}
KALLRECON_COMMIT=
KALLRECON_URL=
EOF
    exit 0
fi

require_file "$DRIVER_DIR/Makefile"
require_file "$DRIVER_DIR/Kconfig"

if [ ! -d "$SRC_DIR/.git" ]; then
    log "Cloning encore_fas into $SRC_DIR"
    rm -rf "$SRC_DIR"
    git clone "$ENCORE_URL" "$SRC_DIR"
else
    log "Using existing encore_fas clone at $SRC_DIR"
fi

git -C "$SRC_DIR" fetch --tags --force origin || true

rev="${ENCORE_FAS_REVISION:-}"
if [ -z "$rev" ]; then
    rev="$(git -C "$SRC_DIR" tag --sort=-version:refname | head -n 1 || true)"
fi
if [ -z "$rev" ]; then
    rev="$(git -C "$SRC_DIR" rev-parse origin/HEAD 2>/dev/null || git -C "$SRC_DIR" rev-parse HEAD)"
fi

commit="$(git -C "$SRC_DIR" rev-parse --verify "${rev}^{commit}" 2>/dev/null || true)"
if [ -z "$commit" ]; then
    git -C "$SRC_DIR" fetch origin "$rev" || die "Cannot fetch encore_fas revision '$rev'"
    commit="$(git -C "$SRC_DIR" rev-parse FETCH_HEAD)"
fi
[ -n "$commit" ] || die "Cannot resolve encore_fas revision '$rev'"

git -C "$SRC_DIR" checkout --force --detach "$commit"
git -C "$SRC_DIR" submodule update --init --recursive --force \
    || die "Failed to initialize encore_fas submodules (KallRecon)"

require_file "$SRC_DIR/kernel/Kconfig"
require_file "$SRC_DIR/kernel/Makefile"
require_file "$SRC_DIR/kernel/kallrecon/deps.mk"

ln -sfn "../encore_fas/kernel" "$DRIVER_DIR/encore_fas"
[ -f "$DRIVER_DIR/encore_fas/Kconfig" ] || die "drivers/encore_fas symlink is broken"

if ! grep -Fqx 'obj-$(CONFIG_ENCORE_FAS) += encore_fas/' "$DRIVER_DIR/Makefile"; then
    printf '\nobj-$(CONFIG_ENCORE_FAS) += encore_fas/\n' >> "$DRIVER_DIR/Makefile"
    log "Added encore_fas entry to drivers/Makefile"
fi
if ! grep -Fqx 'source "drivers/encore_fas/Kconfig"' "$DRIVER_DIR/Kconfig"; then
    sed -i '/^endmenu$/i source "drivers/encore_fas/Kconfig"' "$DRIVER_DIR/Kconfig"
    log "Added encore_fas Kconfig source to drivers/Kconfig"
fi
grep -Fqx 'obj-$(CONFIG_ENCORE_FAS) += encore_fas/' "$DRIVER_DIR/Makefile" || die "drivers/Makefile Encore integration failed"
grep -Fqx 'source "drivers/encore_fas/Kconfig"' "$DRIVER_DIR/Kconfig" || die "drivers/Kconfig Encore integration failed"

# Kconfig: ENCORE_FAS depends on ARM64 && UPROBES. UPROBES has no prompt;
# it is selected by UPROBE_EVENTS (default y? not in GKI defconfig, so set it).
cat > "$FRAG" <<'EOF'
CONFIG_UPROBE_EVENTS=y
CONFIG_ENCORE_FAS=y
EOF

kallrecon_commit="$(git -C "$SRC_DIR/kernel/kallrecon" rev-parse HEAD 2>/dev/null || echo unknown)"
kallrecon_url="$(git -C "$SRC_DIR" config -f .gitmodules --get submodule.kernel/kallrecon.url 2>/dev/null || echo unknown)"
encore_tag="$(git -C "$SRC_DIR" describe --tags --exact-match HEAD 2>/dev/null || echo none)"

cat > "$GALE_STATE_DIR/encore.env" <<EOF
ENCORE_FAS_ENABLED=1
ENCORE_FAS_REVISION_REQUESTED=$rev
ENCORE_FAS_COMMIT=$commit
ENCORE_FAS_TAG=$encore_tag
KALLRECON_COMMIT=$kallrecon_commit
KALLRECON_URL=$kallrecon_url
EOF

log "Encore FAS ready: revision=$rev commit=$commit kallrecon=$kallrecon_commit"
