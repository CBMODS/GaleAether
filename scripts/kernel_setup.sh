#!/usr/bin/env bash
# GaleAether kernel source setup: repo sync, GKI bypass switches, defconfig
# fragment wiring and dirty-flag cleanup for the MGK gale 17.0 workspace.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GALE_PROJECT_ROOT="${GALE_PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/config/build.env"
export GALE_PROJECT_ROOT
. "$GALE_PROJECT_ROOT/scripts/common.sh"

KERNEL_SRC="$KERNEL_WORKDIR/$KERNEL_TREE"
DEVICE_MODULES_DIR_ABS="$KERNEL_WORKDIR/$DEVICE_MODULES_DIR"
STATE_DIR="$GALE_STATE_DIR"

ensure_state

write_source_info() {
    local info="$STATE_DIR/source-info.env"
    : > "$info"

    local manifest_commit="unknown"
    if [ -d "$KERNEL_WORKDIR/.repo/manifests" ] && git -C "$KERNEL_WORKDIR/.repo/manifests" rev-parse HEAD >/dev/null 2>&1; then
        manifest_commit="$(git -C "$KERNEL_WORKDIR/.repo/manifests" rev-parse HEAD)"
    elif [ -d "$KERNEL_WORKDIR/.repo/manifests.git" ] && git -C "$KERNEL_WORKDIR/.repo/manifests.git" rev-parse HEAD >/dev/null 2>&1; then
        manifest_commit="$(git -C "$KERNEL_WORKDIR/.repo/manifests.git" rev-parse HEAD)"
    fi

    local kernel_commit="unknown" device_modules_commit="unknown"
    local mediatek_modules_commit="unknown" build_kernel_commit="unknown"
    local mgk_rules_commit="unknown"
    [ -d "$KERNEL_SRC/.git" ] && kernel_commit="$(git -C "$KERNEL_SRC" rev-parse HEAD)"
    [ -d "$DEVICE_MODULES_DIR_ABS/.git" ] && device_modules_commit="$(git -C "$DEVICE_MODULES_DIR_ABS" rev-parse HEAD)"
    [ -d "$KERNEL_WORKDIR/vendor/mediatek/kernel_modules/.git" ] && mediatek_modules_commit="$(git -C "$KERNEL_WORKDIR/vendor/mediatek/kernel_modules" rev-parse HEAD)"
    [ -d "$KERNEL_WORKDIR/build/kernel/.git" ] && build_kernel_commit="$(git -C "$KERNEL_WORKDIR/build/kernel" rev-parse HEAD)"
    [ -d "$KERNEL_WORKDIR/build/bazel_mgk_rules/.git" ] && mgk_rules_commit="$(git -C "$KERNEL_WORKDIR/build/bazel_mgk_rules" rev-parse HEAD)"

    local actual_kver
    actual_kver="$(kernel_tree_version)"

    {
        echo "MANIFEST_URL=$MANIFEST_URL"
        echo "MANIFEST_BRANCH=$MANIFEST_BRANCH"
        echo "MANIFEST_COMMIT=$manifest_commit"
        echo "KERNEL_VERSION_ACTUAL=$actual_kver"
        echo "KERNEL_COMMIT=$kernel_commit"
        echo "DEVICE_MODULES_COMMIT=$device_modules_commit"
        echo "MEDIATEK_MODULES_COMMIT=$mediatek_modules_commit"
        echo "BUILD_KERNEL_COMMIT=$build_kernel_commit"
        echo "MGK_RULES_COMMIT=$mgk_rules_commit"
    } > "$info"

    log "Source commits recorded in $info"
    cat "$info"
}

kernel_tree_version() {
    awk '/^VERSION =/{v=$3} /^PATCHLEVEL =/{p=$3} /^SUBLEVEL =/{s=$3} END{print v"."p"."s}' "$KERNEL_SRC/Makefile"
}

cmd_init() {
    require_dir "$GALE_PROJECT_ROOT"
    command -v git >/dev/null 2>&1 || die "git not found"

    # repo needs a git identity only when it has to create commits/tags.
    export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-GaleAether}"
    export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-galeaether@localhost}"
    export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-${GIT_AUTHOR_NAME}}"
    export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-${GIT_AUTHOR_EMAIL}}"

    mkdir -p "$KERNEL_WORKDIR"

    if is_on "$SKIP_SYNC" && [ -d "$KERNEL_SRC" ] && [ -d "$DEVICE_MODULES_DIR_ABS" ]; then
        log "SKIP_SYNC=1: reusing existing source tree at $KERNEL_WORKDIR"
    else
        command -v repo >/dev/null 2>&1 || die "repo tool not found in PATH (install repo and add to PATH)"
        if [ ! -d "$KERNEL_WORKDIR/.repo" ]; then
            log "repo init manifest=$MANIFEST_URL branch=$MANIFEST_BRANCH"
            ( cd "$KERNEL_WORKDIR" && repo init -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" --depth=1 )
        else
            log "repo workspace already initialized at $KERNEL_WORKDIR"
        fi
        log "repo sync -c --no-clone-bundle --no-tags -j${SYNC_JOBS}"
        ( cd "$KERNEL_WORKDIR" && repo sync -c --no-clone-bundle --no-tags -j"$SYNC_JOBS" )
    fi

    for p in "$KERNEL_SRC/Makefile" \
             "$DEVICE_MODULES_DIR_ABS/build.sh" \
             "$KERNEL_WORKDIR/vendor/mediatek/kernel_modules" \
             "$KERNEL_WORKDIR/build/kernel" \
             "$KERNEL_WORKDIR/build/bazel_mgk_rules"; do
        [ -e "$p" ] || die "repo sync incomplete, missing: $p"
    done

    # Optional exact pin (tag or commit) inside kernel-6.6.
    local pinned="${KERNEL_COMMIT:-}"
    [ -n "$pinned" ] || pinned="${KERNEL_TAG:-}"
    if [ -n "$pinned" ]; then
        log "Pinning $KERNEL_TREE to $pinned"
        if ! git -C "$KERNEL_SRC" cat-file -e "${pinned}^{commit}" 2>/dev/null; then
            git -C "$KERNEL_SRC" fetch --depth=1 origin "$pinned" 2>/dev/null \
                || git -C "$KERNEL_SRC" fetch --depth=1 https://android.googlesource.com/kernel/common "$pinned" \
                || die "Failed to fetch pinned kernel revision: $pinned"
        fi
        git -C "$KERNEL_SRC" checkout --force --detach "$pinned"
    fi

    local actual
    actual="$(kernel_tree_version)"
    if [ "$actual" != "$KERNEL_VERSION" ]; then
        die "Kernel version mismatch: requested '$KERNEL_VERSION', manifest yielded '$actual'. Manifest branch '$MANIFEST_BRANCH' tracks kernel/common android15-6.6-2026-10. Set KERNEL_TAG (e.g. android15-6.6-2026-10_r1) or KERNEL_COMMIT to pin 6.6.143, or request the matching kernel_version."
    fi
    log "Kernel tree version verified: $actual"

    local device_head="unknown"
    device_head="$(git -C "$DEVICE_MODULES_DIR_ABS" rev-parse HEAD 2>/dev/null || echo unknown)"
    log "Device modules commit: $device_head"

    write_source_info || true

    if [ -d "$KERNEL_WORKDIR/.repo" ]; then
        ( cd "$KERNEL_WORKDIR" && repo manifest -r -o "$STATE_DIR/manifest-resolved.xml" ) >/dev/null 2>&1 \
            || warn "Could not write resolved manifest snapshot"
    fi
}

# ---------------------------------------------------------------------------
# GKI bypass switches (all OFF by default)
# ---------------------------------------------------------------------------

version_bypass_set() {
    local want="$1"   # 1 = bypass (bad_version returns 1), 0 = stock
    local f="$KERNEL_SRC/kernel/module/version.c"
    require_file "$f"
    python3 - "$f" "$want" <<'PY'
import re
import sys

path, want = sys.argv[1], sys.argv[2]
src = open(path, encoding='utf-8').read()
pat = re.compile(r'(bad_version:\n(?:[^\n]*\n){0,6}?[ \t]*return )([01])(;)')
match = pat.search(src)
if not match:
    sys.stderr.write("ERROR: bad_version return pattern not found in %s\n" % path)
    sys.exit(1)
new = pat.sub(lambda m: m.group(1) + want + m.group(3), src, count=1)
if new != src:
    open(path, 'w', encoding='utf-8').write(new)
print("version.c bad_version return %s -> %s" % (match.group(2), want))
PY
}

abi_bypass_set() {
    local enabled="$1"
    local bazel="$KERNEL_SRC/BUILD.bazel"
    require_file "$bazel"
    if is_on "$enabled"; then
        rm -f "$KERNEL_SRC"/android/abi_gki_protected_exports_*
        perl -pi -e 's/^\s*"protected_exports_list"\s*:\s*"android\/abi_gki_protected_exports_aarch64",\s*$//;' "$bazel"
        if grep -q '"protected_exports_list"[[:space:]]*:[[:space:]]*"android/abi_gki_protected_exports_aarch64"' "$bazel"; then
            die "Failed to remove protected_exports_list from $bazel"
        fi
        if ls "$KERNEL_SRC"/android/abi_gki_protected_exports_* >/dev/null 2>&1; then
            die "android/abi_gki_protected_exports_* still exists"
        fi
        log "ABI bypass enabled: removed protected_exports_list and android/abi_gki_protected_exports_*"
    else
        # Restore only if a previous run removed the reference; safe/idempotent.
        local changed=0
        if ! grep -q '"protected_exports_list"[[:space:]]*:[[:space:]]*"android/abi_gki_protected_exports_aarch64"' "$bazel"; then
            changed=1
        fi
        if ls "$KERNEL_SRC"/android/abi_gki_protected_exports_* >/dev/null 2>&1; then
            :
        else
            changed=1
        fi
        if [ "$changed" = "1" ]; then
            git -C "$KERNEL_SRC" checkout -- BUILD.bazel 2>/dev/null || true
            git -C "$KERNEL_SRC" ls-files 'android/abi_gki_protected_exports_*' | while IFS= read -r p; do
                git -C "$KERNEL_SRC" checkout -- "$p"
            done
            log "ABI bypass disabled: restored upstream BUILD.bazel/protected exports"
        else
            log "ABI bypass disabled (stock)"
        fi
    fi
}

protected_modules_bypass_set() {
    local enabled="$1"
    local modules_bzl="$KERNEL_SRC/modules.bzl"
    require_file "$modules_bzl"
    if is_on "$enabled"; then
        sed -i 's/protected_modules = \[.*\]/protected_modules = []/' "$modules_bzl"
        grep -q 'protected_modules = \[\]' "$modules_bzl" \
            || die "Failed to set protected_modules = [] in $modules_bzl"
        log "Protected modules bypass enabled: get_gki_protected_modules_list returns []"
    else
        if grep -q 'protected_modules = \[\]' "$modules_bzl"; then
            git -C "$KERNEL_SRC" checkout -- modules.bzl 2>/dev/null || true
            log "Protected modules bypass disabled: restored upstream modules.bzl"
        else
            log "Protected modules bypass disabled (stock)"
        fi
    fi
}

cmd_bypass() {
    require_dir "$KERNEL_SRC"

    local v a p
    v="$(normalize_bool "${ENABLE_VERSION_BYPASS:-0}")"
    a="$(normalize_bool "${ENABLE_ABI_BYPASS:-0}")"
    p="$(normalize_bool "${ENABLE_PROTECTED_MODULES_BYPASS:-0}")"

    version_bypass_set "$v"
    abi_bypass_set "$a"
    protected_modules_bypass_set "$p"

    {
        echo "ENABLE_VERSION_BYPASS=$v"
        echo "ENABLE_ABI_BYPASS=$a"
        echo "ENABLE_PROTECTED_MODULES_BYPASS=$p"
    } > "$STATE_DIR/bypass.env"

    log "GKI bypass switches: version=$v abi=$a protected_modules=$p"
}

# ---------------------------------------------------------------------------
# Defconfig fragment wiring (MGK uses --defconfig_fragment + exports_files)
# ---------------------------------------------------------------------------

cmd_configure() {
    require_dir "$DEVICE_MODULES_DIR_ABS"
    local frag_dir="$STATE_DIR/fragments"
    local combined="$frag_dir/combined.fragment"
    : > "$combined"

    local order=(
        "$GALE_PROJECT_ROOT/config/gale_defconfig"
        "$frag_dir/ssg.fragment"
        "$frag_dir/kernelsu.fragment"
        "$frag_dir/encore.fragment"
        "$frag_dir/zram.fragment"
    )
    local f
    local raw="$frag_dir/combined.raw.fragment"
    : > "$raw"
    for f in "${order[@]}"; do
        [ -f "$f" ] || continue
        # Keep only valid Kconfig fragment lines; drop comments and blanks.
        grep -E '^(CONFIG_[A-Za-z0-9_]+=|# CONFIG_[A-Za-z0-9_]+ is not set$)' "$f" >> "$raw" || true
    done
    # Deduplicate symbols (last occurrence wins, preserving order). Kleaf's
    # fragment consistency checker runs grep per symbol and breaks on
    # duplicate lines in the fragment.
    python3 - "$raw" "$combined" <<'PY'
import re
import sys

src, dst = sys.argv[1], sys.argv[2]
pat = re.compile(r'^(?:CONFIG_([A-Za-z0-9_]+)=|# CONFIG_([A-Za-z0-9_]+) is not set$)')
entries = {}
for line in open(src, encoding='utf-8'):
    line = line.rstrip('\n')
    m = pat.match(line)
    if not m:
        continue
    key = m.group(1) or m.group(2)
    if key in entries:
        del entries[key]
    entries[key] = line
with open(dst, 'w', encoding='utf-8') as fh:
    for line in entries.values():
        fh.write(line + '\n')
PY
    [ -s "$combined" ] || die "Combined defconfig fragment is empty"
    rm -f "$raw"

    # Sanity: requested features must have produced their fragment.
    if is_on "$ENABLE_SSG" && [ ! -s "$frag_dir/ssg.fragment" ]; then
        die "ENABLE_SSG=1 but ssg.fragment is missing (run apply_patches.sh first)"
    fi
    if is_on "$ENABLE_KERNELSU" && [ ! -s "$frag_dir/kernelsu.fragment" ]; then
        die "ENABLE_KERNELSU=1 but kernelsu.fragment is missing (run setup_kernelsu.sh first)"
    fi
    if is_on "$ENABLE_ENCORE_FAS" && [ ! -s "$frag_dir/encore.fragment" ]; then
        die "ENABLE_ENCORE_FAS=1 but encore.fragment is missing (run setup_encore.sh first)"
    fi
    [ -s "$frag_dir/zram.fragment" ] || die "zram.fragment is missing (run configure_zram.sh first)"

    cp -f "$combined" "$DEVICE_MODULES_DIR_ABS/galeaether.fragment"
    cp -f "$combined" "$STATE_DIR/combined.fragment"
    sha256sum "$DEVICE_MODULES_DIR_ABS/galeaether.fragment" | awk '{print $1}' > "$STATE_DIR/fragment.sha256"

    local build_bazel="$DEVICE_MODULES_DIR_ABS/BUILD.bazel"
    require_file "$build_bazel"
    if ! grep -q 'galeaether.fragment' "$build_bazel"; then
        printf '\nexports_files(["galeaether.fragment"], visibility = ["//visibility:public"])\n' >> "$build_bazel"
        log "Added exports_files for galeaether.fragment to device BUILD.bazel"
    fi

    local dev_mod_name
    dev_mod_name="$(basename "$DEVICE_MODULES_DIR_ABS")"
    local flag="--defconfig_fragment=//${dev_mod_name}:galeaether.fragment"
    local build_sh="$DEVICE_MODULES_DIR_ABS/build.sh"
    require_file "$build_sh"
    if ! grep -qF -- "$flag" "$build_sh"; then
        if ! grep -q -- '--noenable_bzlmod' "$build_sh"; then
            die "$build_sh does not contain --noenable_bzlmod; cannot wire defconfig fragment"
        fi
        sed -i "s|--noenable_bzlmod|--noenable_bzlmod ${flag}|" "$build_sh"
        log "Wired $flag into $build_sh"
    fi
    grep -qF -- "$flag" "$build_sh" || die "Failed to wire defconfig fragment flag into $build_sh"

    log "Configured MGK defconfig fragment: $DEVICE_MODULES_DIR_ABS/galeaether.fragment"
    log "Fragment sha256: $(cat "$STATE_DIR/fragment.sha256")"
}

# ---------------------------------------------------------------------------
# Remove -dirty suffixes caused by working-tree patches
# ---------------------------------------------------------------------------

cmd_clean_dirty() {
    require_dir "$KERNEL_WORKDIR"

    local f
    f="$KERNEL_WORKDIR/build/kernel/kleaf/workspace_status_stamp.py"
    if [ -f "$f" ]; then
        sed -i 's/echo -n -dirty/true/' "$f"
        grep -q 'echo -n -dirty' "$f" && warn "workspace_status_stamp.py dirty pattern still present" || true
    else
        warn "missing $f (skipping dirty cleanup)"
    fi

    f="$KERNEL_WORKDIR/build/kernel/kleaf/impl/stamp.bzl"
    if [ -f "$f" ]; then
        sed -i 's/-maybe-dirty//' "$f"
    else
        warn "missing $f (skipping dirty cleanup)"
    fi

    f="$KERNEL_SRC/scripts/setlocalversion"
    if [ -f "$f" ]; then
        sed -i "s/printf '%s' -dirty/true/" "$f"
    else
        warn "missing $f (skipping dirty cleanup)"
    fi

    f="$KERNEL_SRC/KernelSU-Next/kernel/Kbuild"
    if [ -f "$f" ]; then
        sed -i 's/-dirty//' "$f"
    fi

    log "Dirty-flag string cleanup complete"
}

cmd_info() {
    for f in "$STATE_DIR/source-info.env" "$STATE_DIR/bypass.env" "$STATE_DIR/kernelsu.env" \
             "$STATE_DIR/encore.env" "$STATE_DIR/zram.env" "$STATE_DIR/build.env"; do
        if [ -f "$f" ]; then
            echo "--- $f"
            cat "$f"
        fi
    done
}

usage() {
    cat <<EOF
Usage: $0 <init|bypass|configure|clean_dirty|info>

  init         repo init/sync gale 17.0 manifest into \$KERNEL_WORKDIR and verify kernel version
  bypass       apply/restore GKI bypass switches (ENABLE_*_BYPASS, default all 0)
  configure    assemble galeaether.fragment and wire --defconfig_fragment into MGK build
  clean_dirty  strip -dirty strings from workspace/kernel scripts
  info         print recorded state
EOF
}

cmd="${1:-}"
case "$cmd" in
    init) cmd_init ;;
    bypass) cmd_bypass ;;
    configure) cmd_configure ;;
    clean_dirty) cmd_clean_dirty ;;
    info) cmd_info ;;
    *) usage; exit 1 ;;
esac
